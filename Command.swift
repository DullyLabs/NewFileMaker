import AppKit
import UniformTypeIdentifiers

struct Request: Equatable {
    var command: String
    var items: [URL] = []
    var template: String?

    static let scheme = "newfilemaker", tokenKey = "menuToken"

    func url(token: String) -> URL {
        var parts = URLComponents()
        (parts.scheme, parts.host) = (Self.scheme, command)
        parts.queryItems = [URLQueryItem(name: "token", value: token)] + items.map { URLQueryItem(name: "path", value: $0.path(percentEncoded: false)) }
            + (template.map { [URLQueryItem(name: "template", value: $0)] } ?? [])
        return parts.url!
    }

    init(_ command: String, _ items: [URL] = [], template: String? = nil) { (self.command, self.items, self.template) = (command, items, template) }

    init?(_ url: URL, token: String, templates folder: URL = templatesFolder) {
        guard url.scheme == Self.scheme, let command = url.host(percentEncoded: false), !token.isEmpty,
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              query.first(where: { $0.name == "token" })?.value == token else { return nil }
        let paths = query.filter { $0.name == "path" }.compactMap(\.value)
        guard paths.allSatisfy({ $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) }) else { return nil }
        self.init(command, paths.map { URL(filePath: $0) }, template: query.first { $0.name == "template" }?.value)
        var isFolder: ObjCBool = false
        let oneFolder = paths.count == 1 && FileManager.default.fileExists(atPath: paths[0], isDirectory: &isFolder) && isFolder.boolValue
        switch command {
        case "settings": break
        case "template": guard oneFolder, templates(in: folder).contains(where: { $0.lastPathComponent == template }) else { return nil }
        case _ where fileTypes.contains { "new.\($0.id)" == command }: guard oneFolder else { return nil }
        default: guard !paths.isEmpty, fileActions.contains(where: { $0.message == command }) else { return nil }
        }
    }
}

struct Entry {
    let title: String, icon: NSImage?, request: Request
}

func menuEntries(clicked: [URL], folder shown: URL?, templates folder: URL = templatesFolder) -> [Entry?] {
    var entries: [Entry?] = []
    for action in fileActions where Prefs.isOn(action) {
        let items = clicked.filter(action.takes)
        if !items.isEmpty { entries.append(Entry(title: action.title, icon: symbol(action.symbol), request: Request(action.message, items))) }
    }
    guard let dir = clicked.first.map(folder(for:)) ?? shown else { return entries }
    let types = Prefs.order.filter(Prefs.isOn).map { Entry(title: $0.title, icon: icon($0), request: Request("new.\($0.id)", [dir])) }
    let copies = templates(in: folder).map { Entry(title: $0.deletingPathExtension().lastPathComponent, icon: NSWorkspace.shared.icon(forFile: $0.path), request: Request("template", [dir], template: $0.lastPathComponent)) }
    for group in [types, copies] where !group.isEmpty {
        if !entries.isEmpty { entries.append(nil) }
        entries += group
    }
    return entries
}

func icon(_ type: FileType) -> NSImage { NSWorkspace.shared.icon(for: UTType(filenameExtension: type.ext) ?? .data) }

private func symbol(_ name: String) -> NSImage? {
    let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(paletteColors: [dark ? .white : .black]))
    image?.isTemplate = false
    return image
}
