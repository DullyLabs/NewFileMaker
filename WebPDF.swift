import AppKit
import WebKit

/// Prints HTML to paginated PDFs with an offscreen web view. Scripts never run.
@MainActor final class WebPDF: NSObject, WKNavigationDelegate {
    private let web: WKWebView
    private let window: NSWindow
    private var loaded: CheckedContinuation<Void, Never>?
    private var printed: CheckedContinuation<Bool, Never>?
    private var blocksRemote = false

    override init() {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 1000), configuration: config)
        window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.contentView = web
        web.navigationDelegate = self
    }

    /// Blocks every scheme:// load (images, CSS, fonts, frames, refreshes).
    /// The page (about:blank) and data: URLs don't match, so they still render.
    func blockRemote() async throws {
        guard !blocksRemote else { return }
        let rules = #"[{"trigger":{"url-filter":"^[a-z0-9+.-]+://"},"action":{"type":"block"}}]"#
        if let list = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "BlockRemote", encodedContentRuleList: rules) {
            web.configuration.userContentController.add(list)
        }
        blocksRemote = true
    }

    /// `info` sets the paper and margins.
    func save(html: String, to out: URL, info: NSPrintInfo = NSPrintInfo()) async throws {
        // A server that never answers would hold the PDF up for good, so it is saved without what hasn't loaded.
        let timeout = Task {
            try await Task.sleep(for: .seconds(10))
            web.stopLoading()
            loaded?.resume()
            loaded = nil
        }
        await withCheckedContinuation { loaded = $0; web.loadHTMLString(html, baseURL: nil) }
        timeout.cancel()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = out
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        let op = web.printOperation(with: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        op.view?.frame = web.bounds
        let ok = await withCheckedContinuation {
            printed = $0
            op.runModal(for: window, delegate: self, didRun: #selector(didPrint(_:success:context:)), contextInfo: nil)
        }
        guard ok, FileManager.default.fileExists(atPath: out.path) else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: out.path]) }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { loaded?.resume(); loaded = nil }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { loaded?.resume(); loaded = nil }
    }

    @objc func didPrint(_ op: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
        printed?.resume(returning: success)
        printed = nil
    }
}

/// The alert shown when some PDFs couldn't be saved; each error names its PDF.
func pdfFailureAlert(_ errors: [Error], of source: String = "email") -> (title: String, text: String) {
    let title = errors.count == 1 ? "1 \(source) couldn't be saved as a PDF" : "\(errors.count) \(source)s couldn't be saved as PDFs"
    return (title, errors.map(\.localizedDescription).joined(separator: "\n"))
}
