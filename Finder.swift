import AppKit

let errAEEventNotPermitted = -1743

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
    guard let typed else { return NSWorkspace.shared.activateFileViewerSelecting([file]) }
    NSWorkspace.shared.activateFileViewerSelecting([file])
    typed.release(to: await startRenaming(file))
}

// Finder's process once the file's name is being edited, or nil if that didn't happen.
@MainActor private func startRenaming(_ file: URL) async -> pid_t? {
    let deadline = Date.now + 2
    var finder: pid_t?
    while .now < deadline {
        if let finder {
            if isNaming(file, in: finder) { return finder }
        } else if let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.finder",
                  finderSelection().map(\.standardizedFileURL.path) == [file.standardizedFileURL.path] {
            // Pressed once, and only when the new file alone is selected: a second Return would end the naming.
            finder = app.processIdentifier
            pressReturn(app.processIdentifier)
        }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return nil
}

// Finder takes about a quarter of a second to open the name for editing, and the menu closing swallows keys before that.
// Anything typed in between would be lost or rename another file, so it is held and handed to the name field.
@MainActor final class HeldKeys {
    var holding = false
    private let picksFile: (NSEvent) -> Bool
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

    private func hold(_ event: CGEvent) -> Bool {
        if let finder, !event.flags.contains(.maskCommand) {
            press(event, in: finder)
            return true
        }
        if holding, !event.flags.contains(.maskCommand), let copy = event.copy() {
            events.append(copy)
            return true
        }
        if !holding, let key = NSEvent(cgEvent: event) { holding = picksFile(key) }
        return false
    }

    // Hands over what was typed, or drops it if there's no name field to take it. Keys typed during the handover
    // go the same way for a moment, so they can't overtake the held ones.
    func release(to finder: pid_t? = nil) {
        guard let tap else { return }
        guard let finder else { return CFMachPortInvalidate(tap) }
        self.finder = finder
        for event in events { press(event, in: finder) }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            withExtendedLifetime(self) { CFMachPortInvalidate(tap) }
        }
    }

    private func press(_ event: CGEvent, in pid: pid_t) {
        event.postToPid(pid)
        guard let up = event.copy() else { return }
        up.type = .keyUp
        up.postToPid(pid)
    }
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
