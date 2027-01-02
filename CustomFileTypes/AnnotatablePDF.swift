import AppKit
import UniformTypeIdentifiers

/// "Make PDF for iPad": a PDF of a Markdown file with a wide right margin and loose lines, for writing on with Apple Pencil.
enum AnnotatablePDF {
    /// Saves "<name>.pdf" beside the Markdown file and returns where it went.
    @MainActor static func save(_ markdown: URL, with printer: WebPDF) async throws -> URL {
        let html = try page(decodeText(Data(contentsOf: markdown), charset: nil), at: markdown)
        let folder = markdown.deletingLastPathComponent(), name = markdown.deletingPathExtension().lastPathComponent
        let scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let printedPDF = scratch.appending(path: name + ".pdf")
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 455, height: 652)  // an 11-inch iPad's screen, so a page fills it at actual size
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (50, 50, 36, 140)
        try await printer.blockRemote()
        try await printer.save(html: html, to: printedPDF, info: info)
        // Named only now, and moved rather than written, so it can't replace a PDF made meanwhile.
        let out = uniqueURL(in: folder, name: name, ext: "pdf")
        try FileManager.default.moveItem(at: printedPDF, to: out)
        return out
    }

    private static let css = """
        body { margin: 0; font: 11pt/2 -apple-system, sans-serif; color: #111; overflow-wrap: anywhere }
        h1, h2, h3, h4, h5, h6 { line-height: 1.3; break-after: avoid; margin: 1.6em 0 .7em; font-size: 12pt }
        h1 { font-size: 19pt } h2 { font-size: 15pt }
        body > :first-child { margin-top: 0 }
        p, ul, ol, pre, table, blockquote { margin: 0 0 1.3em }
        p, li { orphans: 2; widows: 2 }
        ul, ol { padding-left: 1.5em } li > p, li > ul, li > ol { margin-bottom: .5em }
        li.task { list-style: none; text-indent: -1.4em }
        li.task > :not(p) { text-indent: 0 }
        blockquote { padding-left: 1em; border-left: 2px solid #bbb; color: #444 }
        code, pre { font: .85em/1.8 Menlo, monospace }
        pre { white-space: pre-wrap; padding-left: 1em; border-left: 2px solid #ddd }
        table { border-collapse: collapse; width: 100%; font-size: 9.5pt; line-height: 1.6 }
        th, td { text-align: left; vertical-align: top; padding: .5em .6em .5em 0; border-bottom: 1px solid #ccc }
        th, td { overflow-wrap: break-word } td a { overflow-wrap: anywhere }
        tr:first-child { font-weight: 600 }
        tr, img { break-inside: avoid } img { max-width: 100%; max-height: 430pt }
        a { color: inherit } hr { border: 0; border-top: 1px solid #ccc; margin: 2em 0 }
        """

    static func page(_ markdown: String, at file: URL) throws -> String {
        let source = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\\A\u{FEFF}?(---\n(?=[\\w\"'-][^\n]*:)(.*\n)*?---(\n|\\z))?", with: "", options: .regularExpression)  // front matter
        let text = try AttributedString(markdown: source, options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible))
        var html = "", open: [PresentationIntent.IntentType] = [], cells = 0
        func close(to depth: Int) { while open.count > depth { html += "</\(tag(open.removeLast().kind))>" } }

        for run in text.runs {
            let blocks = Array((run.presentationIntent?.components ?? []).reversed())
            var content = String(text[run.range].characters)
            let shared = zip(open, blocks).prefix { $0.identity == $1.identity }.count
            close(to: shared)
            for block in blocks.dropFirst(shared) {
                var attributes = ""
                switch block.kind {
                case .tableHeaderRow, .tableRow: cells = 0
                case .tableCell(let column):
                    // Empty cells have no run of their own.
                    while cells < column { html += "<td></td>"; cells += 1 }
                    cells += 1
                    if case .table(let columns)? = open.first(where: { if case .table = $0.kind { true } else { false } })?.kind, columns.indices.contains(column) {
                        attributes = " style='text-align:\(columns[column].alignment)'"
                    }
                case .listItem(let ordinal):
                    attributes = " value=\(ordinal)"
                    for (box, mark) in ["[ ]": "☐", "[x]": "☑", "[X]": "☑"] where content == box || content.hasPrefix(box + " ") {
                        content = mark + content.dropFirst(box.count)
                        attributes += " class=task"
                    }
                default: break
                }
                html += "<\(tag(block.kind))\(attributes)>"
                open.append(block)
            }
            if case .thematicBreak? = blocks.last?.kind { open.removeLast(); continue }  // <hr> has no end tag
            html += inline(content, run, at: file)
        }
        close(to: 0)
        return "<!doctype html><meta charset='utf-8'><style>\(css)</style><body>\(html)"
    }

    private static func inline(_ content: String, _ run: AttributedString.Runs.Run, at file: URL) -> String {
        let style = run.inlinePresentationIntent ?? []
        if style.contains(.inlineHTML) || style.contains(.blockHTML) { return formatting(content) }
        if style.contains(.lineBreak) { return "<br>" }
        var html = escapeHTML(content)
        if let image = run.imageURL.flatMap({ source(of: $0, at: file) }) { html = "<img src=\"\(image)\">" }
        for (intent, tag) in [(InlinePresentationIntent.code, "code"), (.strikethrough, "s"), (.emphasized, "em"), (.stronglyEmphasized, "strong")] where style.contains(intent) {
            html = "<\(tag)>\(html)</\(tag)>"
        }
        return run.link.map { "<a href=\"\(attribute($0.absoluteString))\">\(html)</a>" } ?? html
    }

    /// HTML in the Markdown: plain formatting tags work, comments go, and the rest shows as written.
    private static func formatting(_ html: String) -> String {
        escapeHTML(html.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression))
            .replacingOccurrences(of: "&lt;(/?(?:br|b|i|u|s|em|strong|del|ins|mark|small|sub|sup|kbd|p|div|center|details|summary)) */?&gt;", with: "<$1>", options: [.regularExpression, .caseInsensitive])
    }

    /// The web view can't read files, so images in the Markdown file's folder go in the page itself. nil for others, which show their description.
    private static func source(of image: URL, at file: URL) -> String? {
        if image.scheme?.lowercased() == "data" { return attribute(image.absoluteString) }
        guard let url = URL(string: image.relativeString, relativeTo: file), url.isFileURL, let path = realURL(url),
              let folder = realURL(file.deletingLastPathComponent()), path.path.hasPrefix(folder.path + "/"),
              let type = UTType(filenameExtension: path.pathExtension), type.conforms(to: .image), let data = try? Data(contentsOf: path) else { return nil }
        return "data:\(type.preferredMIMEType ?? "image/png");base64,\(data.base64EncodedString())"
    }

    private static func attribute(_ s: String) -> String { escapeHTML(s).replacingOccurrences(of: "\"", with: "&quot;") }

    private static func tag(_ kind: PresentationIntent.Kind) -> String {
        switch kind {
        case .header(let level): "h\(level)"
        case .orderedList: "ol"
        case .unorderedList: "ul"
        case .listItem: "li"
        case .codeBlock: "pre"
        case .blockQuote: "blockquote"
        case .thematicBreak: "hr"
        case .table: "table"
        case .tableHeaderRow, .tableRow: "tr"
        case .tableCell: "td"
        default: "p"
        }
    }
}
