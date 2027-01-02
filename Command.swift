import AppKit

struct Request: Equatable {
    var command: String
    var items: [URL] = []
    var template: String?
    var asksFinder = false  // for what is selected or open, where the toolbar button isn't told

    static let scheme = "newfilemaker", tokenKey = "menuToken"

    func url(token: String) -> URL {
        var parts = URLComponents()
        (parts.scheme, parts.host) = (Self.scheme, command)
        parts.queryItems = [URLQueryItem(name: "token", value: token)] + items.map { URLQueryItem(name: "path", value: $0.path(percentEncoded: false)) }
            + (template.map { [URLQueryItem(name: "template", value: $0)] } ?? []) + (asksFinder ? [URLQueryItem(name: "ask", value: nil)] : [])
        return parts.url!
    }

    var makesFile: Bool { command == "template" || command.hasPrefix("new.") }

    init(_ command: String, _ items: [URL] = [], template: String? = nil, asksFinder: Bool = false) {
        (self.command, self.items, self.template, self.asksFinder) = (command, items, template, asksFinder)
    }

    init?(_ url: URL, token: String, templates folder: URL = templatesFolder) {
        guard url.scheme == Self.scheme, let command = url.host(percentEncoded: false), !token.isEmpty,
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              query.first(where: { $0.name == "token" })?.value == token else { return nil }
        let paths = query.filter { $0.name == "path" }.compactMap(\.value)
        guard paths.allSatisfy({ $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) }) else { return nil }
        self.init(command, paths.map { URL(filePath: $0) }, template: query.first { $0.name == "template" }?.value, asksFinder: query.contains { $0.name == "ask" })
        if asksFinder, !paths.isEmpty { return nil }
        var isFolder: ObjCBool = false
        let oneFolder = asksFinder || paths.count == 1 && FileManager.default.fileExists(atPath: paths[0], isDirectory: &isFolder) && isFolder.boolValue
        switch command {
        case "settings", "menu": break
        case "template": guard oneFolder, templates(in: folder).contains(where: { $0.lastPathComponent == template }) else { return nil }
        case _ where fileTypes.contains { "new.\($0.id)" == command }: guard oneFolder else { return nil }
        default: guard asksFinder || !paths.isEmpty, fileActions.contains(where: { $0.message == command }) else { return nil }
        }
    }
}

struct Entry {
    let title: String, icon: NSImage?, request: Request?
    var key = "", modifiers: NSEvent.ModifierFlags = .command
}

func entry(for action: FileAction, clicked: [URL], asksFinder: Bool = false) -> Entry? {
    let items = clicked.filter(action.takes)
    guard asksFinder || !items.isEmpty else { return nil }
    return Entry(title: action.title, icon: symbol(action.symbol), request: Request(action.message, items, asksFinder: asksFinder), key: action.key)
}

func menuEntries(clicked: [URL], folder shown: URL?, templates folder: URL = templatesFolder, asksFinder: Bool = false, withServices: Bool = true) -> [Entry?] {
    var entries: [Entry?] = []
    for action in fileActions where Prefs.isOn(action) && (withServices || !action.isService) {
        if let entry = entry(for: action, clicked: clicked, asksFinder: asksFinder) { entries.append(entry) }
    }
    let dir = clicked.first.map(folder(for:)) ?? shown
    guard asksFinder || dir != nil else { return entries }
    let place = dir.map { [$0] } ?? []
    let own = templates(in: folder).enumerated().map { i, file in
        Entry(title: short(file.lastPathComponent), icon: fileIcon(file), request: Request("template", place, template: file.lastPathComponent, asksFinder: asksFinder), key: shortcutDigit(i), modifiers: [.command, .option])
    }
    let types = Prefs.order.filter(Prefs.isOn).enumerated().map { i, type in
        Entry(title: type.title, icon: icon(type), request: Request("new.\(type.id)", place, asksFinder: asksFinder), key: shortcutDigit(i))
    }
    let groups = [own, types].filter { !$0.isEmpty }
    if groups.isEmpty { return entries }
    if !entries.isEmpty { entries.append(nil) }
    let name = dir.map { "“\(short(FileManager.default.displayName(atPath: $0.path)))”" } ?? "Selected or Open Folder"
    entries.append(Entry(title: "New in \(name)", icon: nil, request: nil))
    entries += groups.map { $0.map(Optional.some) }.joined(separator: [nil])
    return entries
}

func short(_ name: String) -> String { name.count > 36 ? "\(name.prefix(18))…\(name.suffix(17))" : name }

private func bitmap(_ size: NSSize, _ draw: (NSRect) -> Void) -> NSImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: size)
    image.addRepresentation(rep)
    return image
}

func fileIcon(_ file: URL) -> NSImage {
    bitmap(NSSize(width: 16, height: 16)) { NSWorkspace.shared.icon(forFile: file.path).draw(in: $0) }
}

func icon(_ type: FileType) -> NSImage? { symbol(type.symbol, type.tint) }

func symbol(_ name: String, _ color: NSColor? = nil) -> NSImage? {
    let plain = color == nil
    let color = color ?? (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .white : .black)
    let style = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
    guard let glyph = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return nil }
    let image = bitmap(NSSize(width: 18, height: 16)) { box in
        let scale = min(1, box.width / glyph.size.width, box.height / glyph.size.height)
        let size = NSSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
        glyph.draw(in: NSRect(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2, width: size.width, height: size.height))
        color.set()
        box.fill(using: .sourceAtop)
    }
    image.isTemplate = plain  // so it turns white on a highlighted row
    return image
}
