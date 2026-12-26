import AppKit
import ServiceManagement
import UniformTypeIdentifiers

// Brings the app forward first: launched from Mail by Alfred, it isn't active.
@MainActor @discardableResult func show(_ alert: NSAlert) -> NSApplication.ModalResponse {
    NSApp.activate()
    defer { delegate.alertClosed() }
    return alert.runModal()
}

@MainActor func show(_ title: String, _ text: String = "") {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    show(alert)
}

// Explains that Automation access to an app is off and offers to open its Settings pane.
@MainActor func showDeniedAlert(_ what: String) {
    let alert = NSAlert()
    alert.messageText = "New File Maker can't see \(what)"
    alert.informativeText = "Allow it in Privacy & Security > Automation."
    alert.addButton(withTitle: "Open Settings")
    alert.addButton(withTitle: "Cancel")
    if show(alert) == .alertFirstButtonReturn {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }
}

enum Choice {
    case type(FileType), template(URL), action(FileAction), openTemplates, mail, settings

    var makesFile: Bool { switch self { case .type, .template: true; default: false } }
}

final class Picker: NSObject {
    var choice: Choice?
    @objc func pick(_ item: NSMenuItem) { choice = item.representedObject as? Choice }
    @objc func close() {}
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var settings = SettingsWindowController(delegate: self)
    private lazy var hotKey = HotKey { [weak self] in self?.shortcutPressed() }
    private var menuOpen = false
    private var savingMail = false
    // The app in front before this one. The shortcut is only taken while that is Finder or Mail.
    private var lastApp: NSRunningApplication?

    private var inMail: Bool { lastApp?.bundleIdentifier == "com.apple.mail" }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSApp.mainMenu = settings.mainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let atLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        let byService = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == false
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        }
        activated(NSWorkspace.shared.frontmostApplication)
        syncServices(onlyNew: true)
        // The shortcut only works while the app runs, so it opens at login unless switched off in Settings.
        if !Prefs.store.bool(forKey: "launched") {
            Prefs.store.set(true, forKey: "launched")
            try? SMAppService.mainApp.register()
        }
        if !atLogin && !byService { opened() }
    }

    // The Finder toolbar button, or opening the app again.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        opened()
        return false
    }

    private func opened() { inMail ? saveMailSelection() : showMenu(at: NSEvent.mouseLocation) }

    private func activated(_ app: NSRunningApplication?) {
        guard let app, app != .current else { return }
        lastApp = app
        registerShortcut()
    }

    func registerShortcut() {
        guard ["com.apple.finder", "com.apple.mail"].contains(lastApp?.bundleIdentifier) else { return hotKey.unregister() }
        hotKey.register(Prefs.shortcut)
    }

    // Hands the keyboard back to the app that was in front.
    func goBack() { lastApp?.activate() }
    func alertClosed() { if settings.window?.isVisible != true { goBack() } }

    func pauseShortcut() { hotKey.unregister() }

    private func shortcutPressed() {
        inMail ? saveMailSelection() : showMenu(at: nil)
    }

    // At a point, or over the front Finder window when opened from the keyboard.
    private func showMenu(at point: NSPoint?, folder: URL? = nil) {
        guard !menuOpen else { return }
        let selection = folder == nil && lastApp?.bundleIdentifier == "com.apple.finder" ? finderSelection() : []
        let picker = Picker(), menu = makeMenu(picker, selection: selection)
        let settingsWasKey = settings.window?.isKeyWindow == true
        NSApp.activate(ignoringOtherApps: true)
        // An open menu holds the shortcut back until it closes, then would open again; a hidden item closes it instead.
        pauseShortcut()
        menuOpen = true
        let typed = HeldKeys { key in
            let item = key.modifierFlags.intersection([.command, .option, .control, .shift]) == .command ? menu.items.first { $0.keyEquivalent == key.charactersIgnoringModifiers }
                : [36, 76].contains(key.keyCode) ? menu.highlightedItem : nil
            return (item?.representedObject as? Choice)?.makesFile == true
        }
        menu.popUp(positioning: nil, at: point ?? menuOrigin(menu.size), in: nil)
        menuOpen = false
        registerShortcut()
        if !settingsWasKey { goBack() }

        if picker.choice?.makesFile == true { typed?.holding = true } else { typed?.release() }
        switch picker.choice {
        case .mail: saveMailSelection()
        case .settings: settings.show()
        case .openTemplates: openTemplatesFolder()
        case .template(let template): create(in: folder, typed: typed) { try copyTemplate(template, to: $0) }
        case .type(let type): create(in: folder, typed: typed) { try makeFile(type, in: $0) }
        case .action(let action): run(action, on: selection)
        case nil: break
        }
    }

    private func makeMenu(_ picker: Picker, selection: [URL]) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ icon: NSImage?, _ choice: Choice, key: String = "") {
            let item = NSMenuItem(title: title, action: #selector(Picker.pick(_:)), keyEquivalent: key)
            item.target = picker
            item.representedObject = choice
            item.image = icon
            item.image?.size = NSSize(width: 18, height: 18)
            if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
            menu.addItem(item)
        }
        func separate() { if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) } }

        let types = Prefs.order.filter(Prefs.isOn)
        for (i, type) in types.enumerated() { add(type.title, icon(type), .type(type), key: shortcutDigit(i)) }
        separate()
        for (i, url) in templates().enumerated() {
            add(url.deletingPathExtension().lastPathComponent, NSWorkspace.shared.icon(forFile: url.path), .template(url), key: shortcutDigit(types.count + i))
        }
        separate()
        for action in fileActions where Prefs.isOn(action) && !action.key.isEmpty && selection.contains(where: action.takes) {
            add(action.title, NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil), .action(action), key: action.key)
        }
        separate()
        // Offered only while Mail is open, so the menu never launches Mail.
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty {
            add("Save Mail Selection as PDF", NSWorkspace.shared.icon(for: .pdf), .mail, key: "s")
        }
        add("Open Templates Folder", NSWorkspace.shared.icon(for: .folder), .openTemplates, key: "o")
        add("Settings…", NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil), .settings, key: ",")
        let shortcut = Prefs.shortcut, close = NSMenuItem(title: "Close", action: #selector(Picker.close), keyEquivalent: shortcut.menuKey)
        close.target = picker
        close.keyEquivalentModifierMask = shortcut.flags
        close.isHidden = true
        close.allowsKeyEquivalentWhenHidden = true
        menu.addItem(close)
        return menu
    }

    private func menuOrigin(_ size: NSSize) -> NSPoint {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        var area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        if let window = windows.first(where: { $0[kCGWindowOwnerPID] as? pid_t == lastApp?.processIdentifier && $0[kCGWindowLayer] as? Int == 0 }),
           let bounds = window[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) {
            area = frame
            area.origin.y = NSScreen.screens[0].frame.maxY - frame.maxY  // from top-left to bottom-left coordinates
        }
        return NSPoint(x: area.midX - size.width / 2, y: area.midY + size.height / 2)
    }

    // Makes a file in the folder (Finder's front one by default) and gets it ready to name, or says why it couldn't.
    private func create(in folder: URL?, typed: HeldKeys?, _ make: (URL) throws -> URL) {
        guard let dir = folder ?? finderDirectory() else {
            typed?.release()
            return showDeniedAlert("your Finder folder")
        }
        do {
            let file = try make(dir)
            Task {
                await reveal(file, typed: typed)
                // Ask once for the access that naming needs; after that it's in Settings.
                if Prefs.renames, !AXIsProcessTrusted(), !Prefs.store.bool(forKey: "askedAccessibility") { askForAccessibility() }
            }
        } catch {
            typed?.release()
            show(NSAlert(error: error))
        }
    }

    private func run(_ action: FileAction, on items: [URL]) {
        switch action.message {
        case "copyPath": copyText(items.map { $0.path(percentEncoded: false) }.map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 })
        case "copyName": copyText(items.map(\.lastPathComponent))
        case "newFileHere": if let item = items.first { showMenu(at: NSEvent.mouseLocation, folder: folder(for: item)) }
        case "addToTemplates":
            do {
                try addTemplates(items)
                settings.show(.templates)
            } catch { show(NSAlert(error: error)) }
        case "annotatablePDF": saveAnnotatable(items.filter(action.takes))
        default: break
        }
    }

    // Services: one method per FileAction.message.
    private func serve(_ message: String, _ pboard: NSPasteboard) {
        let items = pboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        guard let action = fileActions.first(where: { $0.message == message }), !items.isEmpty else { return }
        // After replying, so Finder isn't left waiting on the menu.
        DispatchQueue.main.async { self.run(action, on: items) }
    }
    @objc func copyPath(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { serve("copyPath", pboard) }
    @objc func copyName(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { serve("copyName", pboard) }
    @objc func newFileHere(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { serve("newFileHere", pboard) }
    @objc func addToTemplates(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { serve("addToTemplates", pboard) }
    @objc func annotatablePDF(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { serve("annotatablePDF", pboard) }

    private func saveAnnotatable(_ files: [URL]) {
        Task {
            let printer = WebPDF()
            await savePDFs(of: files, "file") { try await AnnotatablePDF.save($0, with: printer) }
        }
    }

    // Saves each source as a PDF, then selects them in Finder and says which failed.
    private func savePDFs<Source>(of sources: [Source], _ kind: String, _ save: (Source) async throws -> URL) async {
        var saved: [URL] = [], failed: [Error] = []
        for source in sources {
            do { saved.append(try await save(source)) } catch { failed.append(error) }
        }
        if !saved.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(saved) }
        if !failed.isEmpty { let (title, text) = pdfFailureAlert(failed, of: kind); show(title, text) }
    }

    // Saves each email selected in Mail as a PDF in the Finder folder.
    private func saveMailSelection() {
        guard !savingMail else { return }
        let sources: [String]
        switch mailSelection() {
        case .emails(let found) where found.isEmpty: return show("No emails are selected in Mail")
        case .emails(let found): sources = found
        case .denied: return showDeniedAlert("your Mail selection")
        case .failed(let message): return show("New File Maker can't read your Mail selection", message)
        }
        guard let dir = finderDirectory() else { return showDeniedAlert("your Finder folder") }
        savingMail = true
        Task {
            let renderer = EmailPDF()
            await savePDFs(of: sources, "email") { try await renderer.save(source: Data($0.utf8), in: dir) }
            savingMail = false
        }
    }
}

func icon(_ type: FileType) -> NSImage { NSWorkspace.shared.icon(for: UTType(filenameExtension: type.ext) ?? .data) }

func askForAccessibility() {
    Prefs.store.set(true, forKey: "askedAccessibility")
    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
