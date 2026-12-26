import AppKit

// A file type the menu can offer. Extensions with a Templates/Untitled.<ext> copy that blank document instead.
struct FileType: Identifiable {
    let title: String, ext: String
    var body = ""
    var onByDefault = true
    let symbol: String, tint: NSColor
    var id: String { ext }
}

let fileTypes: [FileType] = [
    FileType(title: "Text File", ext: "txt", symbol: "text.alignleft", tint: .systemGray),
    FileType(title: "Markdown File", ext: "md", symbol: "arrow.down.square.fill", tint: .systemBlue),
    FileType(title: "Rich Text", ext: "rtf", body: "{\\rtf1}", symbol: "textformat", tint: .systemPurple),
    FileType(title: "Shell Script", ext: "sh", body: "#!/bin/zsh\n", symbol: "terminal.fill", tint: .systemIndigo),
    FileType(title: "Python Script", ext: "py", symbol: "p.square.fill", tint: .systemTeal),
    FileType(title: "Swift File", ext: "swift", symbol: "swift", tint: .systemOrange),
    FileType(title: "JSON", ext: "json", body: "{}\n", symbol: "curlybraces", tint: .systemBrown),
    FileType(title: "HTML", ext: "html", body: "<!doctype html>\n", symbol: "chevron.left.forwardslash.chevron.right", tint: .systemRed),
    FileType(title: "CSV", ext: "csv", symbol: "tablecells", tint: .systemGreen),
    FileType(title: "Pages Document", ext: "pages", symbol: "pencil.line", tint: .systemOrange),
    FileType(title: "CSS", ext: "css", onByDefault: false, symbol: "paintbrush.fill", tint: .systemPink),
    FileType(title: "JavaScript", ext: "js", onByDefault: false, symbol: "j.square.fill", tint: .systemYellow),
    FileType(title: "TypeScript", ext: "ts", onByDefault: false, symbol: "t.square.fill", tint: .systemBlue),
    FileType(title: "SQL", ext: "sql", onByDefault: false, symbol: "cylinder.split.1x2.fill", tint: .systemTeal),
    FileType(title: "XML", ext: "xml", body: "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n", onByDefault: false, symbol: "tag.fill", tint: .systemBrown),
    FileType(title: "YAML", ext: "yaml", onByDefault: false, symbol: "list.bullet.indent", tint: .systemPink),
]

func makeFile(_ type: FileType, in dir: URL) throws -> URL {
    if let blank = Bundle.main.url(forResource: "Untitled", withExtension: type.ext) { return try copyTemplate(blank, to: dir) }
    let url = uniqueURL(in: dir, ext: type.ext)
    try Data(type.body.utf8).write(to: url, options: .withoutOverwriting)
    if type.ext == "sh" { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
    return url
}

// ⌘1 to ⌘9, then ⌘0, for the first ten files in the menu.
func shortcutDigit(_ index: Int) -> String { index < 10 ? String((index + 1) % 10) : "" }
