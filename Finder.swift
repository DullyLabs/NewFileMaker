import AppKit

let errAEEventNotPermitted = -1743

// Whether Finder may be asked for its folder; with `ask`, macOS prompts if that's undecided, and waits for the answer.
func finderAccess(ask: Bool = false) -> OSStatus {
    let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
    return AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, ask)
}

// The folder open in the front Finder window; nil if Automation access to Finder is off.
func finderDirectory() -> URL? {
    var error: NSDictionary?
    let path = NSAppleScript(source: "tell application \"Finder\" to POSIX path of (insertion location as alias)")?.executeAndReturnError(&error).stringValue
    return newFileFolder(path: path, errorNumber: error?[NSAppleScript.errorNumber] as? Int)
}

// Other script errors (e.g. Finder not running) fall back to the Desktop.
func newFileFolder(path: String?, errorNumber: Int?) -> URL? {
    if errorNumber == errAEEventNotPermitted { return nil }
    return URL(fileURLWithPath: path ?? NSHomeDirectory() + "/Desktop")
}

// The folder the front Finder window shows; nil in Recents and searches.
func frontWindowFolder() -> URL? {
    NSAppleScript(source: "tell application \"Finder\" to POSIX path of (target of front Finder window as alias)")?.executeAndReturnError(nil).stringValue.map { URL(filePath: $0) }
}

enum MailSelection: Equatable { case emails([String]), denied, failed(String) }

// The raw source of each email selected in Mail, or why it couldn't be read.
func mailSelection() -> MailSelection {
    var error: NSDictionary?
    let list = NSAppleScript(source: "tell application \"Mail\"\nset out to {}\nrepeat with m in (get selection)\nset end of out to source of m\nend repeat\nout\nend tell")?.executeAndReturnError(&error)
    return mailSelection(list: list, error: error)
}

func mailSelection(list: NSAppleEventDescriptor?, error: NSDictionary?) -> MailSelection {
    if let error {
        let number = error[NSAppleScript.errorNumber] as? Int
        return number == errAEEventNotPermitted ? .denied : .failed(error[NSAppleScript.errorMessage] as? String ?? "Error \(number ?? 0)")
    }
    return .emails((0..<(list?.numberOfItems ?? 0)).compactMap { list?.atIndex($0 + 1)?.stringValue })
}

func finderSelection() -> [URL] {
    let list = NSAppleScript(source: "tell application \"Finder\"\nset out to {}\nrepeat with i in (get selection as alias list)\nset end of out to POSIX path of i\nend repeat\nout\nend tell")?.executeAndReturnError(nil)
    return (0..<(list?.numberOfItems ?? 0)).compactMap { list?.atIndex($0 + 1)?.stringValue }.map { URL(filePath: $0) }
}

// Selects a new file in Finder and, if allowed, presses Return there so its name is ready to type over.
@MainActor func reveal(_ file: URL, typed: HeldKeys?) async {
    if !selectInPlace(file) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    guard let typed else { return }
    typed.release(to: await startRenaming(file))
}

// Selects without a second window: on the Desktop itself, or by taking the front window into the folder that was
// right-clicked. false leaves it to the usual way, which may open a window.
@MainActor private func selectInPlace(_ file: URL) -> Bool {
    guard finderAccess() == noErr else { return false }  // asking here would interrupt
    let folder = file.deletingLastPathComponent().standardizedFileURL
    func alias(_ url: URL) -> String {
        "(POSIX file \"\(url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" as alias)"
    }
    var enter = "if exists Finder window 1 then\nset there to false\ntry\nset there to (insertion location as alias) is theFolder\nend try\nif not there then set target of front Finder window to theFolder\nend if\n"
    if folder.path != NSHomeDirectory() + "/Desktop" {
        guard finderDirectory()?.standardizedFileURL.path == folder.deletingLastPathComponent().path else { return false }
        enter = "set target of front Finder window to theFolder\n"
    }
    var error: NSDictionary?
    NSAppleScript(source: "set theFolder to \(alias(folder))\nset theFile to \(alias(file))\ntell application \"Finder\"\n\(enter)set selection to theFile\nactivate\nend tell")?.executeAndReturnError(&error)
    return error == nil
}

// Finder's process once the file's name is being edited, or nil if that didn't happen.
@MainActor private func startRenaming(_ file: URL) async -> pid_t? {
    let deadline = Date.now + 2
    var again: Date? = .now + 0.5
    var finder: pid_t?
    while .now < deadline {
        if let finder {
            if isNaming(file, in: finder) { return finder }
            if let due = again, .now > due, isEditing(in: finder) == false {
                again = .now + 0.5
                pressReturn(finder)
            }
        } else if let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.finder" {
            if finderSelection().map(\.standardizedFileURL.path) == [file.standardizedFileURL.path] {
                // Only when the new file alone is selected, and never while naming: a second Return would end it.
                (finder, again) = (app.processIdentifier, .now + 0.5)
                pressReturn(app.processIdentifier)
            } else if let due = again, .now > due {
                // Finder, still settling the last name, can ignore the first selection.
                again = nil
                _ = selectInPlace(file)
            }
        }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return nil
}

// Finder takes about a quarter of a second to open the name for editing, and the menu closing swallows keys before that.
// Anything typed in between would be lost or rename another file, so it is held and handed to the name field.
@MainActor final class HeldKeys {
    var holding = false
    // The shortcut, pressed before the name field opened, and all typed after it: replayed once this file is named.
    static var pressedAgain: ((HeldKeys) -> Void)?
    private var next: [CGEvent] = []
    // Keys waiting to be typed into a menu that isn't open yet, and the mark that lets the tap pass them on.
    private var replay: [CGEvent]?
    private static let mark: Int64 = 0x4E46_4D4B
    private var picksFile: (NSEvent) -> Bool
    private var events: [CGEvent] = []
    private var tap: CFMachPort?
    private var finder: pid_t?

    // Holds from the key press that picks a file in the menu. nil when new files aren't to be renamed, or can't be.
    init?(from picksFile: @escaping (NSEvent) -> Bool) {
        self.picksFile = picksFile
        guard Prefs.renames, AXIsProcessTrusted() else { return nil }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: { _, type, event, me in
            let keep = MainActor.assumeIsolated {
                let keys = Unmanaged<HeldKeys>.fromOpaque(me!).takeUnretainedValue()
                // macOS switches the tap off if Finder is slow to answer a script.
                if type == .tapDisabledByTimeout, let tap = keys.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return type == .keyDown && keys.hold(event)
            }
            return keep ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let tap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes) }
    }

    // Starts over for the next file; what followed the shortcut, and all typed meanwhile, waits for `typeAhead`.
    func restart(from picksFile: @escaping (NSEvent) -> Bool) {
        (self.picksFile, holding, finder, events) = (picksFile, false, nil, [])
        (replay, next) = (Array(next.dropFirst()), [])
    }

    // Once that menu is open. All at once, so nothing typed now can get in between.
    func typeAhead() {
        let keys = replay ?? []
        replay = nil
        for event in keys where !hold(event) {
            event.setIntegerValueField(.eventSourceUserData, value: Self.mark)
            Self.press(event)
        }
    }

    private func hold(_ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == Self.mark { return false }
        let shortcut = Prefs.shortcut, key = NSEvent(cgEvent: event)
        let again = key.flatMap(Shortcut.init).map { $0.keyCode == shortcut.keyCode && $0.modifiers == shortcut.modifiers } == true
        if !again, let key, isSystemShortcut(key) { return false }
        if replay != nil, let copy = event.copy() {
            replay?.append(copy)
            return true
        }
        if holding, !next.isEmpty || again, let copy = event.copy() {
            next.append(copy)
            return true
        }
        if let finder, !event.flags.contains(.maskCommand) {
            Self.press(event, in: finder)
            return true
        }
        if holding, !event.flags.contains(.maskCommand), let copy = event.copy() {
            events.append(copy)
            return true
        }
        if !holding, let key { holding = picksFile(key) }
        return false
    }

    // Hands over what was typed, or drops it if there's no name field to take it. Keys typed during the handover
    // go the same way for a moment, so they can't overtake the held ones.
    func release(to finder: pid_t? = nil) {
        guard let tap else { return }
        replay = nil
        if let finder {
            self.finder = finder
            for event in events { Self.press(event, in: finder) }
        } else if next.isEmpty {
            return CFMachPortInvalidate(tap)
        }
        Task {
            // Long enough for Finder to take the name before the menu opens again.
            try? await Task.sleep(for: .milliseconds(next.isEmpty ? 300 : 150))
            if next.isEmpty { CFMachPortInvalidate(tap) } else { Self.pressedAgain?(self) }  // holds on until the menu is open
        }
    }

    // To one app, or through the system as if typed.
    static func press(_ event: CGEvent, in pid: pid_t? = nil) {
        func post(_ event: CGEvent) { if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) } }
        post(event)
        guard let up = event.copy() else { return }
        up.type = .keyUp
        post(up)
    }
}

func isSystemShortcut(_ key: NSEvent) -> Bool {
    let held = key.modifierFlags.intersection([.command, .option, .control, .shift])
    guard !held.isDisjoint(with: [.command, .control]) else { return false }
    let char = key.charactersIgnoringModifiers?.first ?? " "
    return !(held == .command && "1234567890cntpso,".contains(char) || held == [.command, .option] && char.isNumber)
}

private func isEditing(in pid: pid_t) -> Bool? {
    var element: CFTypeRef?, role: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString, &element)
    guard let element, AXUIElementCopyAttributeValue(element as! AXUIElement, kAXRoleAttribute as CFString, &role) == .success else { return nil }
    return [kAXTextFieldRole, kAXTextAreaRole].contains(role as? String)
}

// The focused text holds the file's name, with or without its extension, so it isn't a search field or another rename.
private func isNaming(_ file: URL, in pid: pid_t) -> Bool {
    var element: CFTypeRef?, role: CFTypeRef?, value: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString, &element)
    guard let element else { return false }
    AXUIElementCopyAttributeValue(element as! AXUIElement, kAXRoleAttribute as CFString, &role)
    AXUIElementCopyAttributeValue(element as! AXUIElement, kAXValueAttribute as CFString, &value)
    return [kAXTextFieldRole, kAXTextAreaRole].contains(role as? String)
        && [file.lastPathComponent, file.deletingPathExtension().lastPathComponent].contains(value as? String)
}

private func pressReturn(_ pid: pid_t) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 36, keyDown: down)
        event?.flags = []  // ⌘ may still be held from ⌘1
        event?.postToPid(pid)
    }
}
