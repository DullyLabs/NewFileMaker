import Foundation

// A file type the menu can offer. Extensions with a Templates/Untitled.<ext> copy that blank document instead.
struct FileType: Identifiable {
    let title: String, ext: String
    var body = ""
    var onByDefault = true
    var id: String { ext }
}

let fileTypes: [FileType] = [
    FileType(title: "Text File", ext: "txt"),
    FileType(title: "Markdown File", ext: "md"),
    FileType(title: "Rich Text", ext: "rtf", body: "{\\rtf1}"),
    FileType(title: "Shell Script", ext: "sh", body: "#!/bin/zsh\n"),
    FileType(title: "Python Script", ext: "py"),
    FileType(title: "Swift File", ext: "swift"),
    FileType(title: "JSON", ext: "json", body: "{}\n"),
    FileType(title: "HTML", ext: "html", body: "<!doctype html>\n"),
    FileType(title: "CSV", ext: "csv"),
    FileType(title: "Pages Document", ext: "pages"),
    FileType(title: "CSS", ext: "css", onByDefault: false),
    FileType(title: "JavaScript", ext: "js", onByDefault: false),
    FileType(title: "TypeScript", ext: "ts", onByDefault: false),
    FileType(title: "SQL", ext: "sql", onByDefault: false),
    FileType(title: "XML", ext: "xml", body: "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n", onByDefault: false),
    FileType(title: "YAML", ext: "yaml", onByDefault: false),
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
