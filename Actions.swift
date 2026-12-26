import AppKit
import UniformTypeIdentifiers

// What can be done to files selected in Finder: from its right-click menu and from New File Maker's own menu.
struct FileAction: Identifiable {
    let title: String, summary: String, symbol: String, message: String
    let key: String  // ⌘ shortcut in New File Maker's menu
    var onByDefault = false
    var accepts = "public.item"  // the type of file it works on
    var id: String { message }

    func takes(_ file: URL) -> Bool {
        if message == "addToTemplates" && !canBeTemplate(file) { return false }
        guard accepts != "public.item", let wanted = UTType(accepts) else { return true }
        return UTType(filenameExtension: file.pathExtension)?.conforms(to: wanted) == true
    }
}

let fileActions: [FileAction] = [
    FileAction(title: "Copy Full Path", summary: "One path per line", symbol: "link", message: "copyPath", key: "c", onByDefault: true),
    FileAction(title: "Copy Name", summary: "One name per line", symbol: "textformat", message: "copyName", key: "n"),
    FileAction(title: "Add to Templates", summary: "Copies it into your templates", symbol: "square.on.square", message: "addToTemplates", key: "t"),
    FileAction(title: "Make Annotatable PDF", summary: "Markdown files, with room to write by hand", symbol: "applepencil.and.scribble", message: "annotatablePDF", key: "p", onByDefault: true, accepts: "net.daringfireball.markdown"),
]

func copyText(_ lines: [String]) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
}

// The folder a new file goes in when made from a right-clicked item: that folder, or the one the file is in.
func folder(for item: URL) -> URL {
    let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return values?.isDirectory == true && values?.isPackage != true ? item : item.deletingLastPathComponent()
}
