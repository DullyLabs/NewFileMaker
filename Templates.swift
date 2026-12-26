import AppKit

// Files dropped here show up in the menu; picking one copies it into the Finder folder.
let realHome = URL(filePath: String(cString: getpwuid(getuid()).pointee.pw_dir))
let templatesFolder = realHome.appending(path: "Library/Application Support/NewFileMaker/Templates")

func canBeTemplate(_ item: URL) -> Bool {
    let path = item.resolvingSymlinksInPath().standardizedFileURL.path
    let standard = ["", "Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Public", "Applications", "Library",
                    "Library/Mobile Documents/com~apple~CloudDocs"].map { realHome.appending(path: $0).standardizedFileURL.path }
    return !standard.contains(path) && (try? item.resourceValues(forKeys: [.isVolumeKey]))?.isVolume != true
        && !templatesFolder.path.hasPrefix(path + "/") && path != templatesFolder.path
}

// The item itself, never what a symlink points to.
func allowDelete(_ item: URL) {
    guard let none = acl_init(0) else { return }
    acl_set_link_np(item.path, ACL_TYPE_EXTENDED, none)
    acl_free(UnsafeMutableRawPointer(none))
}

// Where it went, to bring it back from.
func trashTemplate(_ template: URL) throws -> URL {
    allowDelete(template)
    var trashed: NSURL?
    try FileManager.default.trashItem(at: template, resultingItemURL: &trashed)
    return trashed! as URL
}

// The folder's visible items (files, folders and packages alike), in Finder's name order.
func templates(in folder: URL = templatesFolder) -> [URL] {
    let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
}

func uniqueURL(in dir: URL, name: String = "Untitled", ext: String) -> URL {
    let url = { (n: Int) in dir.appendingPathComponent((n == 1 ? name : "\(name) \(n)") + (ext.isEmpty ? "" : ".\(ext)")) }
    var n = 1
    while FileManager.default.fileExists(atPath: url(n).path) { n += 1 }
    return url(n)
}

// Copies a template (the file a symlink points to) under its own name, dated now so it sorts as new.
func copyTemplate(_ template: URL, to dir: URL) throws -> URL {
    let url = uniqueURL(in: dir, name: template.deletingPathExtension().lastPathComponent, ext: template.pathExtension)
    try FileManager.default.copyItem(at: template.resolvingSymlinksInPath(), to: url)
    allowDelete(url)
    try? FileManager.default.setAttributes([.creationDate: Date(), .modificationDate: Date()], ofItemAtPath: url.path)
    return url
}

func addTemplates(_ items: [URL], to folder: URL = templatesFolder) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard items.allSatisfy(canBeTemplate) else {
        throw NSError(domain: "NewFileMaker", code: 1, userInfo: [NSLocalizedDescriptionKey: "Your home folder, Desktop and other standard folders can't be templates."])
    }
    for item in items { _ = try copyTemplate(item, to: folder) }
}

func openTemplatesFolder() {
    try? FileManager.default.createDirectory(at: templatesFolder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(templatesFolder)
}
