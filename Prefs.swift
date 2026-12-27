import AppKit
import Carbon

struct Shortcut: Codable, Equatable {
    var keyCode: Int, modifiers: UInt, key: String

    static let standard = Shortcut(keyCode: kVK_Space, modifiers: NSEvent.ModifierFlags.control.rawValue, key: "Space")

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var label: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + key
    }

    // As a menu item's key equivalent.
    var menuKey: String {
        if key.hasPrefix("F"), let n = Int(key.dropFirst()) { return String(UnicodeScalar(NSF1FunctionKey + n - 1)!) }
        return key == "Space" ? " " : key.lowercased()
    }

    var carbonModifiers: Int {
        let map: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return map.filter { flags.contains($0.0) }.map(\.1).reduce(0, |)
    }

    init(keyCode: Int, modifiers: UInt, key: String) { (self.keyCode, self.modifiers, self.key) = (keyCode, modifiers, key) }

    // nil unless ⌃, ⌥ or ⌘ is held (or it's a function key), so typing in Finder never opens the menu.
    init?(_ event: NSEvent) {
        let named = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                     kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟"]
        let functions = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
                         kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        let code = Int(event.keyCode), flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let function = functions.firstIndex(of: code).map { "F\($0 + 1)" }
        guard function != nil || !flags.isDisjoint(with: [.control, .option, .command]) else { return nil }
        guard let key = function ?? named[code] ?? event.characters(byApplyingModifiers: [])?.uppercased(), !key.isEmpty else { return nil }
        self.init(keyCode: code, modifiers: flags.rawValue, key: key)
    }
}

enum Prefs {
    static var store: UserDefaults = .standard

    static func key(_ type: FileType) -> String { "type.\(type.id)" }
    static func key(_ action: FileAction) -> String { "action.\(action.id)" }
    static func isOn(_ type: FileType) -> Bool { store.object(forKey: key(type)) as? Bool ?? type.onByDefault }
    static func isOn(_ action: FileAction) -> Bool { action.isService || store.object(forKey: key(action)) as? Bool ?? action.onByDefault }

    // Menu order, so any type can be ⌘1. Types added since it was saved go last.
    static var order: [FileType] {
        get {
            let saved = store.stringArray(forKey: "typeOrder") ?? []
            return saved.compactMap { id in fileTypes.first { $0.id == id } } + fileTypes.filter { !saved.contains($0.id) }
        }
        set { store.set(newValue.map(\.id), forKey: "typeOrder") }
    }

    static let renameKey = "renameNewFiles"
    static var renames: Bool { store.object(forKey: renameKey) as? Bool ?? true }

    static var shortcut: Shortcut {
        get { store.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "shortcut") }
    }
}
