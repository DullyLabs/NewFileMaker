// Run: xcrun --sdk macosx swiftc Finder.swift Templates.swift WebPDF.swift EmailPDF.swift CustomFileTypes/*.swift FileTypes.swift Actions.swift Prefs.swift tests/main.swift -o $TMPDIR/nfm-tests && $TMPDIR/nfm-tests
import AppKit
import Network
import PDFKit

let fm = FileManager.default
let root = URL(filePath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory()).appending(path: UUID().uuidString)
let src = root.appending(path: "Templates"), out = root.appending(path: "out")
try fm.createDirectory(at: src.appending(path: "Skeleton/sub"), withIntermediateDirectories: true)
try fm.createDirectory(at: out, withIntermediateDirectories: true)
for name in ["starter.sh", "Makefile", "invoice 10.txt", "invoice 9.txt", ".DS_Store", "Skeleton/sub/a.txt"] { try Data().write(to: src.appending(path: name)) }
try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: src.appending(path: "starter.sh").path)
defer { try? fm.removeItem(at: root) }

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { exit(1) } }

check(templates(in: src).map(\.lastPathComponent) == ["invoice 9.txt", "invoice 10.txt", "Makefile", "Skeleton", "starter.sh"], "Finder name order, hidden files skipped")
check(templates(in: root.appending(path: "missing")).isEmpty, "missing folder lists nothing")
let names = try ["Makefile", "Makefile", "starter.sh", "starter.sh", "Skeleton"].map { try copyTemplate(src.appending(path: $0), to: out).lastPathComponent }
check(names == ["Makefile", "Makefile 2", "starter.sh", "starter 2.sh", "Skeleton"], "copies keep the template's name, numbered, no trailing dot")
check(fm.isExecutableFile(atPath: out.appending(path: "starter.sh").path), "scripts stay executable")
check(fm.fileExists(atPath: out.appending(path: "Skeleton/sub/a.txt").path), "folders are copied whole")
check(uniqueURL(in: out, name: "Email", ext: "pdf").lastPathComponent == "Email.pdf", "email PDF names unchanged")
check(newFileFolder(path: nil, errorNumber: errAEEventNotPermitted) == nil, "Finder access denied gives no folder, not the Desktop")
check(newFileFolder(path: nil, errorNumber: -600)?.path == NSHomeDirectory() + "/Desktop", "other script errors fall back to the Desktop")
check(newFileFolder(path: "/tmp/x/", errorNumber: nil)?.path == "/tmp/x", "the Finder folder is used when allowed")
check(cappedFileName(String(repeating: "é", count: 300)).utf8.count <= 240, "long non-Latin subjects fit in a file name")
check(MIMEPart(raw: "\nbody").headers.isEmpty && MIMEPart(raw: "\nbody").body == "body", "a part opening with a blank line has no headers")
check(String(decoding: decodeQP("caf=C3=A9 \u{4F60}"), as: UTF8.self) == "café \u{4F60}", "quoted-printable with non-Latin text does not crash")
check(mailSelection(list: nil, error: [NSAppleScript.errorNumber: errAEEventNotPermitted]) == .denied, "Mail access off is reported, not read as no emails")
check(mailSelection(list: nil, error: [NSAppleScript.errorNumber: -600, NSAppleScript.errorMessage: "Mail isn’t running."]) == .failed("Mail isn’t running."), "other Mail script errors are reported")
check(pdfFailureAlert([CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: "/ro/Hi.pdf"])]).title == "1 email couldn't be saved as a PDF", "a failed PDF is counted in the alert")
check(pdfFailureAlert([CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: "/ro/Hi.pdf"])]).text.contains("Hi.pdf"), "the alert names the PDF that failed")

// Saving an email as a PDF makes no network requests (issue #5).
var hits = 0
let listener = try NWListener(using: .tcp, on: .any)
listener.newConnectionHandler = { c in hits += 1; c.cancel() }
listener.start(queue: .main)
while (listener.port?.rawValue ?? 0) == 0 { RunLoop.main.run(until: .now + 0.05) }
let remote = "http://127.0.0.1:\(listener.port!.rawValue)"
let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=="
let email = """
Subject: Tracked\nContent-Type: multipart/related; boundary=b\n\n--b\nContent-Type: text/html\n
<meta http-equiv="refresh" content="0;url=\(remote)/x"><link rel=stylesheet href="\(remote)/s.css"><link rel=preconnect href="\(remote)">
<style>@import url(\(remote)/i.css); @font-face{font-family:f;src:url(\(remote)/f.woff)} p{font-family:f;background:url(\(remote)/b.png)}</style>
<p>Hi</p><img src="\(remote)/p.png"><img srcset="\(remote)/s.png 2x"><iframe src="\(remote)/frame"></iframe><img src="cid:pic">
--b\nContent-Type: image/png\nContent-ID: <pic>\nContent-Transfer-Encoding: base64\n\n\(png)\n--b--\n
"""
_ = NSApplication.shared
var saved: URL?
var saveError: Error?
Task { @MainActor in
    do { saved = try await EmailPDF().save(source: Data(email.utf8), in: out) } catch { saveError = error }
}
while saved == nil && saveError == nil { RunLoop.main.run(until: .now + 0.05) }
RunLoop.main.run(until: .now + 1) // give a late meta refresh time to fire
check(saveError == nil && PDFDocument(url: saved!)?.string?.contains("Hi") == true, "an email with remote content still saves as a PDF of the email")
check(hits == 0, "saving an email as a PDF makes no network requests (\(hits) made)")

// Annotatable PDFs.
let markdown = """
---\ntitle: hidden\n---\n# Heading & co\n\n\(String(repeating: "Plenty of words to fill the column. ", count: 60))\n
- [ ] open\n- [x] done\n\n| A | B |\n|:--|--:|\n| | 2 |\n\n---\n\n```\na < b\n```\n\n![alt](my%20pic.png)\n
"""
let note = out.appending(path: "Note.md")
let html = try AnnotatablePDF.page(markdown, at: note)
check(html.contains("<h1>Heading &amp; co</h1>") && !html.contains("hidden"), "headings are escaped and front matter is left out")
check(html.contains("☐ open") && html.contains("☑ done"), "tasks get boxes")
check(html.contains("<td></td><td style='text-align:right'>2</td>"), "an empty table cell keeps the next one in its column")
check(html.contains("<hr><pre>a &lt; b"), "rules and code blocks")
try Data(base64Encoded: png)!.write(to: out.appending(path: "my pic.png"))
check(try AnnotatablePDF.page(markdown, at: note).contains("src=\"data:image/png;base64,"), "images beside the file go in the page")
try Data(markdown.utf8).write(to: note)
check(try AnnotatablePDF.page("---\n\nIntro\n\n---\n\nRest", at: note).contains("Intro"), "a document opening with a rule keeps its text")
check(try AnnotatablePDF.page("- [ ]\n- [x] b", at: note).contains("☐</p>"), "a task with no text gets a box")
let stuck = out.appending(path: "Stuck.md"), long = String(repeating: "abcdefghij", count: 12)
try Data("Text ![x](http://10.255.255.1/x.png)\n\n| A | B |\n|--|--|\n| one | https://x.y/\(long) |\n".utf8).write(to: stuck)
var stuckPDFs: [URL] = []
for _ in 1...2 {
    Task { @MainActor in
        do { stuckPDFs.append(try await AnnotatablePDF.save(stuck, with: WebPDF())) } catch { saveError = error }
    }
}
var notes: [URL] = []
Task { @MainActor in
    do { let printer = WebPDF(); for _ in 1...2 { notes.append(try await AnnotatablePDF.save(note, with: printer)) } } catch { saveError = error }
}
while notes.count < 2 && saveError == nil { RunLoop.main.run(until: .now + 0.05) }
check(notes.map(\.lastPathComponent) == ["Note.pdf", "Note 2.pdf"], "a second PDF never replaces the first, which may have handwriting on it")
let pdf = PDFDocument(url: notes[0])!
check(pdf.pageCount > 1 && pdf.page(at: 0)!.bounds(for: .mediaBox).size == CGSize(width: 455, height: 652), "pages are the size of an iPad screen")
let ink = pdf.page(at: 0)!.selection(for: pdf.page(at: 0)!.bounds(for: .mediaBox))!.bounds(for: pdf.page(at: 0)!)
check(ink.minX >= 34 && ink.maxX > 250 && ink.maxX <= 317, "the right margin is left clear (\(ink))")
let limit = Date.now + 25
while stuckPDFs.count < 2 && saveError == nil && .now < limit { RunLoop.main.run(until: .now + 0.05) }
check(Set(stuckPDFs.map(\.lastPathComponent)) == ["Stuck.pdf", "Stuck 2.pdf"], "PDFs made at once get their own names, even when an image never loads")
let wide = PDFDocument(url: stuckPDFs[0])!.page(at: 0)!, wideInk = wide.selection(for: wide.bounds(for: .mediaBox))!.bounds(for: wide)
check(wideInk.maxX <= 317, "a long link in a table stays out of the margin (\(wideInk))")
let annotate = fileActions.first { $0.message == "annotatablePDF" }!
check(annotate.takes(note) && !annotate.takes(out.appending(path: "a.txt")) && fileActions[0].takes(out), "only Markdown files can be made annotatable")

let suite = UUID().uuidString
Prefs.store = UserDefaults(suiteName: suite)!
defer { Prefs.store.removePersistentDomain(forName: suite) }
check(Prefs.order.filter(Prefs.isOn).map(\.ext) == ["txt", "md", "rtf", "sh", "py", "swift", "json", "html", "csv", "pages"], "the menu starts with the ten original types")
Prefs.store.set(["md", "gone", "txt"], forKey: "typeOrder")
check(Prefs.order.prefix(3).map(\.ext) == ["md", "txt", "rtf"] && Prefs.order.count == fileTypes.count, "a saved order skips removed types and appends new ones")
check([0, 8, 9, 10].map(shortcutDigit) == ["1", "9", "0", ""], "⌘1 to ⌘9, then ⌘0, then none")
let script = try makeFile(fileTypes.first { $0.ext == "sh" }!, in: out)
check(try String(contentsOf: script, encoding: .utf8) == "#!/bin/zsh\n" && fm.isExecutableFile(atPath: script.path), "new shell scripts are executable")
check(Prefs.shortcut.label == "⌃Space", "the shortcut starts as ⌃Space")
func press(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> Shortcut? {
    Shortcut(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
}
check(press(49, []) == nil && press(49, .shift) == nil, "a key without ⌃, ⌥ or ⌘ can't be the shortcut")
check(press(96, [])?.label == "F5" && press(49, [.control, .option])?.label == "⌃⌥Space", "function keys and named keys can")
let mine = "com.dulangaj.NewFileMaker - Copy Name - copyName"
let status = servicesStatus(["other": ["a": 1], mine: ["key_equivalent": "@c"]]) { $0.id == "copyPath" }
check((status["other"] as? [String: Int]) == ["a": 1] && (status[mine] as? [String: Any])?["key_equivalent"] as? String == "@c", "other apps' services and a shortcut on ours are kept")
check((status[mine] as? [String: Any])?["enabled_context_menu"] as? Bool == false, "an action switched off leaves the right-click menu")
check(servicesStatus([mine: ["enabled_context_menu": true]], onlyNew: true) { _ in false }[mine] as? [String: Bool] == ["enabled_context_menu": true], "launching leaves switches set in System Settings alone")
let package = out.appending(path: "Doc.rtfd")
try fm.createDirectory(at: package, withIntermediateDirectories: true)
check(folder(for: out).path == out.path && folder(for: script).path == out.path && folder(for: package).path == out.path, "New File Here uses a folder itself, or the folder a file or document is in")
