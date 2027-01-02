// Run: xcrun --sdk macosx swiftc Finder.swift Templates.swift WebPDF.swift EmailPDF.swift CustomFileTypes/*.swift FileTypes.swift Actions.swift Prefs.swift Command.swift FinderExtension.swift tests/main.swift -o $TMPDIR/nfm-tests && $TMPDIR/nfm-tests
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

// PDFs for iPad.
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
let inner = out.appending(path: "Inner"), innerNote = inner.appending(path: "Inner.md")
try fm.createDirectory(at: inner.appending(path: "pics"), withIntermediateDirectories: true)
for name in ["pics/a.png", "notes.txt", "plain"] { try Data(base64Encoded: png)!.write(to: inner.appending(path: name)) }
try fm.createSymbolicLink(at: inner.appending(path: "link.png"), withDestinationURL: out.appending(path: "my pic.png"))
func images(_ source: String) throws -> Int { try AnnotatablePDF.page("![words](\(source))", at: innerNote).components(separatedBy: "<img").count - 1 }
for source in ["pics/a.png", inner.path.replacingOccurrences(of: " ", with: "%20") + "/pics/a.png", "data:image/png;base64,\(png)"] { check(try images(source) == 1, "an image in the file's folder is shown (\(source.prefix(12)))") }
for source in ["../my%20pic.png", "pics/../../my%20pic.png", "%2e%2e/my%20pic.png", out.path + "/my%20pic.png", "file://" + out.path + "/my%20pic.png", "link.png", "notes.txt", "plain", "\(remote)/p.png"] {
    check(try images(source) == 0 && AnnotatablePDF.page("![words](\(source))", at: innerNote).contains("words"), "others show their description (\(source.prefix(12)))")
}
let written = try AnnotatablePDF.page("a<br>b H<sub>2</sub>O <!-- todo --> <img src=\"\(remote)/p.png\">\n\n<iframe src='\(remote)/f'></iframe>\n\n<b onclick=x>c</b>", at: innerNote)
check(written.contains("a<br>b H<sub>2</sub>O") && !written.contains("todo"), "line breaks and other plain HTML formatting work, and comments are left out")
check(written.contains("&lt;img src=") && written.contains("&lt;iframe") && written.contains("&lt;b onclick"), "other HTML shows as written")
try Data("Hi ![x](\(remote)/p.png)\n\n<img src=\"\(remote)/h.png\">\n\n<style>@import url(\(remote)/i.css)</style>\n\n<meta http-equiv=\"refresh\" content=\"0;url=\(remote)/x\">".utf8).write(to: innerNote)
var innerPDF: URL?
Task { @MainActor in
    do { innerPDF = try await AnnotatablePDF.save(innerNote, with: WebPDF()) } catch { saveError = error }
}
while innerPDF == nil && saveError == nil { RunLoop.main.run(until: .now + 0.05) }
RunLoop.main.run(until: .now + 1)
check(saveError == nil && PDFDocument(url: innerPDF!)?.string?.contains("Hi") == true && hits == 0, "a PDF for iPad is made offline (\(hits) requests)")
var offline: Bool?
Task { @MainActor in
    do { let printer = WebPDF(); try await printer.blockRemote(); try await printer.save(html: "<img src='\(remote)/p.png'>Hi", to: out.appending(path: "Offline.pdf")); offline = true } catch { saveError = error }
}
while offline == nil && saveError == nil { RunLoop.main.run(until: .now + 0.05) }
check(saveError == nil && hits == 0, "a page with web images is saved without loading them")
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
check(Set(stuckPDFs.map(\.lastPathComponent)) == ["Stuck.pdf", "Stuck 2.pdf"], "PDFs made at once get their own names")
let wide = PDFDocument(url: stuckPDFs[0])!.page(at: 0)!, wideInk = wide.selection(for: wide.bounds(for: .mediaBox))!.bounds(for: wide)
check(wideInk.maxX <= 317, "a long link in a table stays out of the margin (\(wideInk))")
let annotate = fileActions.first { $0.message == "annotatablePDF" }!
check(annotate.takes(note) && !annotate.takes(out.appending(path: "a.txt")) && fileActions[0].takes(out), "only Markdown files can be made into a PDF for iPad")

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
func system(_ char: String, _ flags: NSEvent.ModifierFlags) -> Bool {
    isSystemShortcut(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: char, charactersIgnoringModifiers: char, isARepeat: false, keyCode: 0)!)
}
check(system("\t", .command) && system(" ", .command) && system("q", .command) && system("3", [.command, .shift]) && system("\u{F702}", .control), "system shortcuts are never held")
check(!system("a", []) && !system("A", .shift) && !system("1", .command) && !system("0", [.command, .option]) && !system("n", .command), "menu keys and names are")
let package = out.appending(path: "Doc.rtfd")
try fm.createDirectory(at: package, withIntermediateDirectories: true)
check(folder(for: out).path == out.path && folder(for: script).path == out.path && folder(for: package).path == out.path, "a new file uses a folder itself, or the folder a file or document is in")


// Finder's menu.
Prefs.store.removeObject(forKey: "typeOrder")
func titles(_ clicked: [URL], _ shown: URL?) -> [String] { menuEntries(clicked: clicked, folder: shown, templates: src).map { $0?.title ?? "-" } }
let types = Prefs.order.filter(Prefs.isOn).map(\.title), copies = ["invoice 9.txt", "invoice 10.txt", "Makefile", "Skeleton", "starter.sh"]
let made = ["New in “out”"] + copies + ["-"] + types
check(titles([], out) == made, "a folder's background says where, then lists templates, then types")
check(titles([note], out) == ["Copy Full Path", "Make PDF for iPad", "-"] + made, "Markdown files add the PDF")
check(titles([script], out).first == "Copy Full Path" && !titles([script], out).contains("Make PDF for iPad"), "other files don't")
let mixed = menuEntries(clicked: [script, note], folder: out, templates: src).compactMap { $0 }
check(mixed.first { $0.title == "Make PDF for iPad" }?.request?.items == [note] && mixed.first { $0.title == "Copy Full Path" }?.request?.items.count == 2, "several files: each action gets the ones it takes")
check(mixed.first { $0.title == "Text File" }?.request?.items.map(\.path) == [out.path], "a new file goes beside the right-clicked one")
for action in [fileActions[0], annotate] { Prefs.store.set(false, forKey: Prefs.key(action)) }
check(titles([note], out).first == "Copy Full Path" && !titles([note], out).contains("Make PDF for iPad"), "an action switched off leaves the menu; Copy Full Path has no switch")

let listed = menuEntries(clicked: [], folder: out, templates: src).compactMap { $0 }
check(listed.first { $0.title == "Text File" }?.key == "1" && listed.first { $0.title == "Text File" }?.modifiers == .command, "⌘1 is the first type, whatever the templates")
check(listed.first { $0.title == "invoice 9.txt" }?.modifiers == [.command, .option] && listed[0].request == nil, "templates take ⌥⌘, and the heading does nothing")
check(short(String(repeating: "a", count: 36)).count == 36 && short(String(repeating: "a", count: 50) + ".rtf").count == 36 && short(String(repeating: "a", count: 50) + ".rtf").hasSuffix(".rtf"), "long names are cut in the middle")
check(fileTypes.allSatisfy { icon($0) != nil } && Set(fileTypes.map { "\($0.symbol) \($0.tint)" }).count == fileTypes.count, "every type has its own icon")

// What the app accepts from that menu.
let folderItem = [URL(filePath: out.path)], noteItem = [URL(filePath: note.path)]
func accepted(_ request: Request) -> Request? { Request(request.url, templates: src) }
for request in [Request("new.txt", folderItem), Request("copyPath", noteItem + folderItem), Request("template", folderItem, template: "Makefile"), Request("settings"), Request("menu")] {
    check(accepted(request)?.command == request.command && accepted(request)?.items.map(\.path) == request.items.map(\.path) && accepted(request)?.template == request.template, "\(request.command) goes through")
}
var ownToken = audit_token_t(), ownCount = mach_msg_type_number_t(MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size)
_ = withUnsafeMutablePointer(to: &ownToken) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(ownCount)) { task_info(mach_task_self_, task_flavor_t(TASK_AUDIT_TOKEN), $0, &ownCount) } }
check(!FinderExtension.isMenu(withUnsafeBytes(of: ownToken) { Data($0) }) && !FinderExtension.isMenu(Data()) && !FinderExtension.sent(nil), "requests come from the Finder menu only")
check(accepted(Request("delete", noteItem)) == nil && accepted(Request("new.exe", folderItem)) == nil, "unknown commands are refused")
check(accepted(Request("new.txt", noteItem)) == nil && accepted(Request("copyPath")) == nil && accepted(Request("copyPath", [URL(filePath: "/nope")])) == nil, "a new file needs a folder, and actions need real files")
for request in [Request("new.txt", asksFinder: true), Request("copyPath", asksFinder: true), Request("template", template: "Makefile", asksFinder: true)] {
    check(accepted(request) == request, "\(request.command) goes through for the app to ask Finder where")
}
check(accepted(Request("delete", asksFinder: true)) == nil && accepted(Request("new.txt", folderItem, asksFinder: true)) == nil, "asking Finder needs a known command and no path")
let asking = menuEntries(clicked: [], folder: nil, templates: src, asksFinder: true).compactMap { $0 }
check(asking.contains { $0.title == "Copy Full Path" } && asking.allSatisfy { $0.request?.asksFinder != false }, "the toolbar button lists everything in iCloud")
check(!menuEntries(clicked: noteItem, folder: nil, templates: src, copiesPath: false).contains { $0?.title == "Copy Full Path" }, "Copy Full Path isn't in the menu beside its own item")
check(accepted(Request("template", folderItem, template: "../out")) == nil, "only files in the templates folder are copied")

// A template can be a link to a file or folder kept elsewhere.
let links = root.appending(path: "links")
try fm.createDirectory(at: links, withIntermediateDirectories: true)
func linked(_ name: String, _ target: String) throws -> URL {
    try fm.createSymbolicLink(atPath: links.appending(path: name).path, withDestinationPath: target)
    return links.appending(path: name)
}
check(fm.fileExists(atPath: try copyTemplate(linked("Kit", src.appending(path: "Skeleton").path), to: links).appending(path: "sub/a.txt").path), "a linked template is copied whole")
for (i, target) in [realHome.path, realHome.path + "/Documents", realHome.path.uppercased() + "/documents", "/System/Volumes/Data" + realHome.path + "/Desktop", links.path + "/Kit/../../../../../../../../..", "/"].enumerated() {
    check(try !canBeTemplate(linked("Link \(i)", target)), "a link to a standard folder or disk can't be a template (\(i))")
}

// The toolbar button.
let ours: [String: Any] = ["_CFURLAliasData": Data("x/NewFileMaker.app/y".utf8)], theirs: [String: Any] = ["_CFURLAliasData": Data("x/Other.app".utf8)]
let before: [String: Any] = ["TB Item Identifiers": ["com.apple.finder.loc ", "com.apple.finder.loc ", "com.apple.finder.SRCH"], "TB Item Plists": ["0": ours, "1": theirs], "TB Display Mode": 2]
let on = FinderExtension.toolbarConfiguration(before, button: true)
check(on["TB Item Identifiers"] as? [String] == ["com.apple.finder.loc ", FinderExtension.id, "com.apple.finder.SRCH"], "the button goes before search, and our old dragged one goes")
check((on["TB Item Plists"] as? [String: [String: Data]])?["0"] == theirs as? [String: Data] && on["TB Display Mode"] as? Int == 2, "other apps' buttons and settings are kept")
check(FinderExtension.toolbarConfiguration(on, button: true)["TB Item Identifiers"] as? [String] == on["TB Item Identifiers"] as? [String], "turning it on twice adds one")
check(FinderExtension.toolbarConfiguration(on, button: false)["TB Item Identifiers"] as? [String] == ["com.apple.finder.loc ", "com.apple.finder.SRCH"], "off removes it")

check(!canBeTemplate(realHome) && !canBeTemplate(realHome.appending(path: "Desktop/")) && !canBeTemplate(URL(filePath: "/")) && canBeTemplate(note), "home, standard folders and disks can't be templates")
check((try? addTemplates([realHome.appending(path: "Desktop")], to: src)) == nil && !menuEntries(clicked: [realHome.appending(path: "Downloads")], folder: nil, templates: src).contains { $0?.request?.command == "addToTemplates" }, "nor added from any menu")
let locked = out.appending(path: "Locked")
try fm.createDirectory(at: locked, withIntermediateDirectories: true)
let chmod = Process()
(chmod.executableURL, chmod.arguments) = (URL(filePath: "/bin/chmod"), ["+a", "group:everyone deny delete", locked.path])
try chmod.run(); chmod.waitUntilExit()
let kept = try copyTemplate(locked, to: src)
check((try? fm.removeItem(at: kept)) != nil, "a copy of a delete-protected folder can be removed")

// Removing a symlinked template leaves the protection on what it points to.
let link = src.appending(path: "Link")
try fm.createSymbolicLink(at: link, withDestinationURL: locked)
func protected(_ url: URL) -> Bool {
    guard let acl = acl_get_file(url.path, ACL_TYPE_EXTENDED) else { return false }
    acl_free(UnsafeMutableRawPointer(acl))
    return true
}
allowDelete(link)
check(protected(locked), "a symlinked template's target keeps its ACL")
allowDelete(locked)
check(!protected(locked), "the item itself loses it")
