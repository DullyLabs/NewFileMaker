import AppKit
import FinderSync
import ServiceManagement

// Brings the app forward first: launched from Mail by Alfred, it isn't active.
@MainActor @discardableResult func show(_ alert: NSAlert) -> NSApplication.ModalResponse {
    NSApp.activate(ignoringOtherApps: true)
    defer { delegate.alertClosed() }
    return alert.runModal()
}

@MainActor func show(_ title: String, _ text: String = "") {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    show(alert)
}

// Explains that Automation access to Finder or Mail is off, and where the switch hides.
@MainActor func showDeniedAlert(_ app: String) {
    let alert = NSAlert()
    alert.messageText = "New File Maker can't see your \(app == "Mail" ? "Mail selection" : "Finder folder")"
    alert.informativeText = "In the window that opens, click the arrow beside NewFileMaker, then switch on \(app)."
    alert.addButton(withTitle: "Open Settings")
    alert.addButton(withTitle: "Cancel")
    if show(alert) == .alertFirstButtonReturn {
        openPrivacySettings("Automation")
    }
}

final class Picker: NSObject {
    var request: Request?
    @objc func pick(_ item: NSMenuItem) { request = item.representedObject as? Request }
    @objc func close() {}
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    // Built on first use, so starting in the background stays quick.
    private var builtSettings: SettingsWindowController?
    private var settings: SettingsWindowController {
        builtSettings = builtSettings ?? SettingsWindowController(delegate: self)
        return builtSettings!
    }
    private lazy var hotKey = HotKey { [weak self] in self?.shortcutPressed() }
    private var menuOpen = false
    private var savingMail = false
    // The app in front before this one. The shortcut is only taken while that is Finder or Mail.
    private var lastApp: NSRunningApplication?

    private var inMail: Bool { lastApp?.bundleIdentifier == "com.apple.mail" }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    // The right-click item for cloud folders, where Finder hides extensions' menus.
    @objc func openMenu(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let items = files(pboard)
        guard !items.isEmpty else { return }
        // After replying, so Finder isn't left waiting on the menu.
        DispatchQueue.main.async { self.showMenu(clicked: items) }
    }

    // Copy Full Path's own right-click item, in every folder.
    @objc func copyPath(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let items = files(pboard)
        if !items.isEmpty { copyPaths(items) }
    }

    // Convert's own right-click item, on Markdown files in every folder.
    @objc func annotatablePDF(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let items = files(pboard)
        // After replying, so Finder isn't left waiting on the PDFs.
        DispatchQueue.main.async { self.handle(Request("annotatablePDF", items)) }
    }

    private func files(_ pboard: NSPasteboard) -> [URL] {
        (pboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []).map { $0.standardizedFileURL }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let atLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        let byRequest = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == false
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        }
        activated(NSWorkspace.shared.frontmostApplication)
        HeldKeys.pressedAgain = { [weak self] held in self?.showMenu(after: held) }
        if Prefs.store.string(forKey: Request.tokenKey) == nil { Prefs.store.set(UUID().uuidString, forKey: Request.tokenKey) }
        // The shortcut only works while the app runs, so it opens at login unless switched off in Settings.
        let firstLaunch = !Prefs.store.bool(forKey: "launched")
        if firstLaunch {
            Prefs.store.set(true, forKey: "launched")
            try? SMAppService.mainApp.register()
        }
        if firstLaunch {
            settings.show(.general)
        } else if !atLogin && !byRequest {
            opened()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let token = Prefs.store.string(forKey: Request.tokenKey) else { return }
        for url in urls {
            guard let request = Request(url, token: token) else { continue }
            DispatchQueue.main.async { self.handle(request) }
        }
    }

    private func handle(_ request: Request, typed: HeldKeys? = nil) {
        if request.asksFinder { return ask(request) }
        switch request.command {
        case "settings": return settings.show()
        case "menu": return showMenu()
        case "openTemplates": return openTemplatesFolder()
        case "mail": return saveMailSelection()
        case "allowFinder": return allowFinder()
        default: break
        }
        if let action = fileActions.first(where: { $0.message == request.command }) { return run(action, on: request.items.filter(action.takes)) }
        let typed = typed ?? HeldKeys { _ in false }
        typed?.holding = true
        let folder = request.items[0]
        if let type = fileTypes.first(where: { "new.\($0.id)" == request.command }) {
            create(typed) { try makeFile(type, in: folder) }
        } else if let name = request.template {
            create(typed) { try copyTemplate(templatesFolder.appending(path: name), to: folder) }
        }
    }

    // Fills in what the toolbar button wasn't told. With no folder to use, as in Recents, the menu says where a file would go.
    private func ask(_ request: Request) {
        guard finderAccess() == noErr else { return allowFinder() }
        let selection = finderSelection()
        var request = request
        request.asksFinder = false
        if let action = fileActions.first(where: { $0.message == request.command }) {
            let chosen = action.isService && selection.isEmpty ? frontWindowFolder().map { [$0] } ?? [] : selection
            request.items = chosen.filter(action.takes)
            if request.items.isEmpty { return show("Nothing to use “\(action.title)” on", "Select a file in Finder first.") }
        } else {
            guard let dir = selection.first.map(folder(for:)) ?? frontWindowFolder() else { return showMenu() }
            request.items = [dir]
        }
        handle(request)
    }

    // Opening the app again.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        opened()
        return false
    }

    private func opened() { inMail ? saveMailSelection() : settings.show() }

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
    func alertClosed() { if builtSettings?.window?.isVisible != true { goBack() } }

    func showSettings() { settings.show() }

    func pauseShortcut() { hotKey.unregister() }

    private func shortcutPressed() {
        inMail ? saveMailSelection() : showMenu()
    }

    // Over the front Finder window, or at the pointer for right-clicked items.
    private func showMenu(after previous: HeldKeys? = nil, clicked: [URL]? = nil) {
        guard !menuOpen else { previous?.release(); return }
        let selection = clicked ?? (lastApp?.bundleIdentifier == "com.apple.finder" ? finderSelection() : [])
        // As from right-click: inside a selected folder, else beside the selected file, else the front window's.
        // nil with Finder access off: the menu still opens, for everything that needs no folder.
        let dir = selection.first.map(folder(for:)) ?? finderDirectory()
        let picker = Picker(), menu = makeMenu(picker, selection: selection, in: dir, withServices: clicked == nil)
        let settingsWasKey = builtSettings?.window?.isKeyWindow == true
        NSApp.activate(ignoringOtherApps: true)
        // An open menu holds the shortcut back until it closes, then would open again; a hidden item closes it instead.
        pauseShortcut()
        menuOpen = true
        let picks: (NSEvent) -> Bool = { key in
            let held = key.modifierFlags.intersection([.command, .option, .control, .shift])
            let item = [36, 76].contains(key.keyCode) ? menu.highlightedItem
                : menu.items.first { $0.keyEquivalentModifierMask == held && $0.keyEquivalent == key.charactersIgnoringModifiers }
            return (item?.representedObject as? Request)?.makesFile == true
        }
        previous?.restart(from: picks)
        let typed = previous ?? HeldKeys(from: picks)
        // Keys typed ahead of this menu go to it once it is open.
        if let previous {
            RunLoop.current.add(Timer(timeInterval: 0.1, repeats: false) { _ in MainActor.assumeIsolated { previous.typeAhead() } }, forMode: .common)
        }
        menu.popUp(positioning: nil, at: clicked == nil ? menuOrigin(menu.size) : NSEvent.mouseLocation, in: nil)
        menuOpen = false
        registerShortcut()
        if !settingsWasKey { goBack() }

        if picker.request?.makesFile != true { typed?.release() }
        if let request = picker.request { handle(request, typed: typed) }
    }

    private func makeMenu(_ picker: Picker, selection: [URL], in dir: URL?, withServices: Bool) -> NSMenu {
        var entries = menuEntries(clicked: selection, folder: dir, withServices: withServices)
        if dir == nil {
            entries = [Entry(title: "Finder access is off", icon: nil, request: nil),
                       Entry(title: "Allow Finder Access…", icon: symbol("lock.open"), request: Request("allowFinder"))]
        }
        if !entries.isEmpty { entries.append(nil) }
        // Offered only while Mail is open, so the menu never launches Mail.
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty {
            entries.append(Entry(title: "Save Mail Selection as PDF", icon: symbol("envelope"), request: Request("mail"), key: "s"))
        }
        entries.append(Entry(title: "Open Templates Folder", icon: symbol("folder"), request: Request("openTemplates"), key: "o"))
        entries.append(Entry(title: "Settings…", icon: symbol("gearshape"), request: Request("settings"), key: ","))

        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            guard let entry else { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: entry.title, action: #selector(Picker.pick(_:)), keyEquivalent: entry.key)
            item.keyEquivalentModifierMask = entry.modifiers
            item.target = picker
            item.representedObject = entry.request
            item.isEnabled = entry.request != nil
            item.image = entry.icon
            if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
            menu.addItem(item)
        }
        let shortcut = Prefs.shortcut, close = NSMenuItem(title: "Close", action: #selector(Picker.close), keyEquivalent: shortcut.menuKey)
        close.target = picker
        close.keyEquivalentModifierMask = shortcut.flags
        close.isHidden = true
        close.allowsKeyEquivalentWhenHidden = true
        menu.addItem(close)
        return menu
    }

    // The menu's top left: centred over the front Finder window, and kept on that window's screen.
    private func menuOrigin(_ size: NSSize) -> NSPoint {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        var area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        if let window = windows.first(where: { $0[kCGWindowOwnerPID] as? pid_t == lastApp?.processIdentifier && $0[kCGWindowLayer] as? Int == 0 }),
           let bounds = window[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) {
            area = frame
            area.origin.y = NSScreen.screens[0].frame.maxY - frame.maxY  // from top-left to bottom-left coordinates
        }
        let center = NSPoint(x: area.midX, y: area.midY)
        let screen = (NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: center.x - size.width / 2, y: min(max(center.y + size.height / 2, screen.minY + size.height), screen.maxY))
    }

    // Makes a file and gets it ready to name, or says why it couldn't.
    private func create(_ typed: HeldKeys?, _ make: () throws -> URL) {
        do {
            let file = try make()
            Task {
                await reveal(file, typed: typed)
                if Prefs.renames, !AXIsProcessTrusted(), !Prefs.store.bool(forKey: "explainedNaming") { explainNaming() }
            }
        } catch {
            typed?.release()
            show(NSAlert(error: error))
        }
    }

    // Says once, when it first matters, why the new file isn't being named.
    private func explainNaming() {
        Prefs.store.set(true, forKey: "explainedNaming")
        let alert = NSAlert()
        alert.messageText = "Press Return to name your file"
        alert.informativeText = "Then type a name and press Return again. New File Maker can press the first Return for you."
        alert.addButton(withTitle: "Allow…")
        alert.addButton(withTitle: "Not Now").keyEquivalent = "\u{1b}"
        guard show(alert) == .alertFirstButtonReturn else { return }
        settings.show(.general)
        askForAccessibility()
    }

    private func run(_ action: FileAction, on items: [URL]) {
        switch action.message {
        case "copyPath": copyPaths(items)
        case "copyName": copyText(items.map(\.lastPathComponent))
        case "addToTemplates":
            do {
                try addTemplates(items)
                settings.show(.templates)
            } catch { show(NSAlert(error: error)) }
        case "annotatablePDF": saveAnnotatable(items)
        default: break
        }
    }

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
        case .denied: return showDeniedAlert("Mail")
        case .failed(let message): return show("New File Maker can't read your Mail selection", message)
        }
        guard let dir = finderDirectory() else { return showDeniedAlert("Finder") }
        savingMail = true
        Task {
            let renderer = EmailPDF()
            await savePDFs(of: sources, "email") { try await renderer.save(source: Data($0.utf8), in: dir) }
            savingMail = false
        }
    }
}

// macOS may show its own prompt only once, so after that its Settings pane is opened too.
func askForAccessibility() {
    if Prefs.store.bool(forKey: "askedAccessibility") { openPrivacySettings("Accessibility") }
    Prefs.store.set(true, forKey: "askedAccessibility")
    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
}

func openPrivacySettings(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
}

// The prompt, or the way to the switch if the answer was already no.
func allowFinder() {
    DispatchQueue.global().async {
        let denied = finderAccess() == errAEEventNotPermitted
        if !denied { _ = finderAccess(ask: true) }
        // The prompt leaves Finder in front.
        DispatchQueue.main.async { MainActor.assumeIsolated { denied ? showDeniedAlert("Finder") : delegate.showSettings() } }
    }
}

// For build.sh: a new version of the extension only loads in a new Finder. A button dragged in by hand,
// from an older version, is swapped for the new one in the same restart.
if CommandLine.arguments.contains("--restart-finder") {
    Task { @MainActor in
        let dragged = FinderExtension.hasDraggedButton
        if dragged { await FinderExtension.turnOn() }
        let done = dragged ? await FinderExtension.setButton(true) : await FinderExtension.restartFinder()
        exit(done ? 0 : 1)
    }
    RunLoop.main.run()
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
