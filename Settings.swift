import ServiceManagement
import SwiftUI

enum Pane: Int, CaseIterable {
    case general, types, actions, templates

    var title: String { ["General", "File Types", "Right-Click Menu", "Templates"][rawValue] }
    var symbol: String { ["gearshape", "doc", "contextualmenu.and.cursorarrow", "square.on.square"][rawValue] }
}

// What the panes read from outside the app; refreshed whenever the window comes forward.
@MainActor final class SettingsModel: ObservableObject {
    unowned let delegate: AppDelegate
    @Published var shortcut = Prefs.shortcut
    @Published var canRename = AXIsProcessTrusted()
    @Published var login = SMAppService.mainApp.status
    @Published var files: [URL] = []
    @Published var menuOn = false
    @Published var buttonOn = false
    @Published var error: String?
    @Published var templateError: String?
    @Published var finderBusy = false
    // Finder not running says nothing about access, so it isn't asked for then.
    @Published var finder = finderAccess()
    var finderAllowed: Bool { [noErr, OSStatus(procNotFound)].contains(finder) }
    @Published var trashed: [(from: URL, to: URL)] = []
    @Published var turningOn = false
    private var restarting = false

    init(delegate: AppDelegate) { self.delegate = delegate }

    // Run every second while the window shows, so only changes are published.
    func refresh() {
        func set<Value: Equatable>(_ key: ReferenceWritableKeyPath<SettingsModel, Value>, _ new: Value) {
            if self[keyPath: key] != new { self[keyPath: key] = new }
        }
        set(\.canRename, AXIsProcessTrusted())
        set(\.login, SMAppService.mainApp.status)
        set(\.files, templates())
        set(\.menuOn, FinderExtension.isOn)
        if !restarting {
            set(\.buttonOn, menuOn && FinderExtension.hasButton)
            let access = finderAccess()
            if access != OSStatus(procNotFound) { set(\.finder, access) }
        }
    }

    // Also swaps a button dragged in by hand for the extension's own.
    func turnOnMenu() {
        guard !turningOn else { return }
        turningOn = true
        Task {
            await FinderExtension.turnOn()
            turningOn = false
            refresh()
            // Finder won't add the button again by itself after an uninstall.
            if menuOn && (FinderExtension.hasDraggedButton || Prefs.store.bool(forKey: "restoreButton")) {
                Prefs.store.removeObject(forKey: "restoreButton")
                setButton(true)
            }
        }
    }

    func setButton(_ on: Bool) {
        guard !restarting else { return }
        (buttonOn, finderBusy, restarting) = (on, false, true)
        Task {
            finderBusy = !(await FinderExtension.setButton(on))
            try? await Task.sleep(for: .seconds(1))
            restarting = false
            refresh()
            delegate.showSettings()
        }
    }

    // Leaves nothing in Finder or at login. Templates and settings stay for a reinstall.
    func uninstall() {
        guard !restarting else { return }
        let alert = NSAlert()
        alert.messageText = "Uninstall New File Maker?"
        alert.informativeText = "This moves the app to the Trash and restarts Finder. Your templates and settings stay."
        alert.addButton(withTitle: "Uninstall").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard show(alert) == .alertFirstButtonReturn else { return }
        (finderBusy, restarting) = (false, true)
        Task {
            let hadButton = FinderExtension.hasButton
            guard await FinderExtension.setButton(false, meanwhile: FinderExtension.turnOff) else {
                restarting = false
                show("Finder is busy", "Try again when it has finished.")
                return
            }
            try? await SMAppService.mainApp.unregister()
            Prefs.store.removeObject(forKey: "launched")  // so a reinstall opens at login again
            Prefs.store.set(hadButton, forKey: "restoreButton")
            do { try FileManager.default.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil) } catch { show(NSAlert(error: error)) }
            NSApp.terminate(nil)
        }
    }

    // Each tab shows only its own error.
    func attempt(_ error: ReferenceWritableKeyPath<SettingsModel, String?>, _ work: () throws -> Void) {
        do { try work(); self[keyPath: error] = nil } catch let failure { self[keyPath: error] = failure.localizedDescription }
        refresh()
    }

    func set(_ new: Shortcut) {
        (Prefs.shortcut, shortcut) = (new, new)
        delegate.registerShortcut()
        refresh()
    }
}

// A pane whose rows take the keyboard: ↑ and ↓ move between them, Space or Return presses one.
// Works with macOS's own Keyboard Navigation switch off.
private struct KeyRows<Content: View>: View {
    let ids: [String]
    let press: (String) -> Void
    var delete: ((String) -> Void)?
    var move: ((String, Int) -> Void)?
    @ViewBuilder let content: (FocusState<String?>.Binding) -> Content
    @FocusState private var focus: String?
    @State private var last: String?

    var body: some View {
        ScrollViewReader { scroll in
            Form { content($focus) }
                .formStyle(.grouped)
                .onKeyPress(keys: [.upArrow, .downArrow]) { key in
                    let step = key.key == .downArrow ? 1 : -1
                    if key.modifiers.contains(.option), let focus, let move {
                        move(focus, step)
                        scroll.scrollTo(focus)
                        return .handled
                    }
                    let now = focus.flatMap(ids.firstIndex) ?? -1
                    let next = min(max(now + step, 0), ids.count - 1)
                    if ids.indices.contains(next) {
                        focus = ids[next]
                        scroll.scrollTo(ids[next])
                    }
                    return .handled
                }
                .onKeyPress(keys: [.space, .return]) { _ in
                    guard let focus else { return .ignored }
                    press(focus)
                    return .handled
                }
                .onKeyPress(keys: [.delete, .deleteForward, "\u{7F}"]) { _ in
                    guard let focus, let delete else { return .ignored }
                    delete(focus)
                    return .handled
                }
        }
        .onAppear { (focus, last) = (ids.first, ids.first) }
        .onChange(of: focus) { _, new in if let new { last = new } }
        // A deleted row takes the focus with it; the row now in its place gets it.
        .onChange(of: ids) { old, new in
            guard let last, !new.contains(last), let at = old.firstIndex(of: last), !new.isEmpty else { return }
            focus = new[min(at, new.count - 1)]
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification).receive(on: RunLoop.main)) { _ in
            if focus == nil { focus = ids.first }
        }
    }
}

private extension View {
    func row(_ id: String, _ focus: FocusState<String?>.Binding) -> some View {
        self.id(id)
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 8, style: .continuous).inset(by: -6))
            .focusable(interactions: .edit).focused(focus, equals: id)
    }
}

// Something to switch on, and why. It stays put once on, so nothing moves under the pointer.
private struct SetupRow: View {
    let title: String, why: String, done: Bool, button: String
    var busy = false
    let action: () -> Void

    var body: some View {
        LabeledContent {
            if done {
                Label { Text("On") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            } else if busy {
                ProgressView().controlSize(.small)
            } else {
                Button(button, action: action).buttonStyle(.borderedProminent)
            }
        } label: {
            Text(title)
            Text(why).foregroundStyle(.secondary)
        }
    }
}

private struct MenuRow: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        SetupRow(title: "Right-click menu", why: "New File Maker, in Finder", done: model.menuOn, button: "Turn On", busy: model.turningOn, action: model.turnOnMenu)
    }
}

private struct GeneralPane: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(Prefs.renameKey) private var renames = true
    @State private var recorder: Any?

    private var opensAtLogin: Binding<Bool> {
        Binding { model.login == .enabled } set: { on in
            model.attempt(\.error) { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        }
    }

    private var hasButton: Binding<Bool> { Binding { model.buttonOn } set: { model.setButton($0) } }

    private func allowRenaming() {
        renames = true
        askForAccessibility()
    }

    var body: some View {
        KeyRows(ids: ["menu", "button", "finder", "rename", "shortcut", "login", "uninstall", "quit"], press: press) { focus in
            Section {
                MenuRow(model: model).row("menu", focus)
                Toggle(isOn: hasButton) {
                    Text("Button in Finder toolbar")
                    Text(model.finderBusy ? "Finder is busy, so nothing changed. Try again when it has finished." : "Same menu. Restarts Finder")
                        .foregroundStyle(.secondary)
                }
                .disabled(!model.menuOn).row("button", focus)
                SetupRow(title: "Finder access", why: model.finder == errAEEventNotPermitted ? "Off" : "Puts new files in the open folder",
                         done: model.finderAllowed, button: model.finder == errAEEventNotPermitted ? "Open Settings…" : "Allow…", action: allowFinder)
                    .row("finder", focus)
                Group {
                    if model.canRename {
                        Toggle(isOn: $renames) {
                            Text("Name new files right away")
                            Text("No need to press Return first").foregroundStyle(.secondary)
                        }
                    } else {
                        SetupRow(title: "Name new files right away", why: "Skips pressing Return first", done: false, button: "Allow…", action: allowRenaming)
                    }
                }
                .row("rename", focus)
            } header: {
                Text("Right-click in Finder, or press \(model.shortcut.label), to make a new file.")
                    .font(.headline).foregroundStyle(.primary)
            }
            Section {
                LabeledContent {
                    Button(recorder == nil ? model.shortcut.label : "Press keys…") { record() }
                } label: {
                    Text("Shortcut")
                    Text("In Mail, saves emails as PDFs").foregroundStyle(.secondary)
                }
                .row("shortcut", focus)
                Toggle(isOn: opensAtLogin) {
                    Text("Open at login")
                    Text("So the shortcut always works").foregroundStyle(.secondary)
                }
                .row("login", focus)
                if model.login == .requiresApproval {
                    Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error = model.error { Text(error).foregroundStyle(.red) }
            } footer: {
                HStack {
                    Button("Uninstall…", action: model.uninstall).row("uninstall", focus)
                    Spacer()
                    Button("Quit  ⌘Q") { NSApp.terminate(nil) }.row("quit", focus)
                }
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func press(_ id: String) {
        switch id {
        case "shortcut": record()
        case "menu": if !model.menuOn { model.turnOnMenu() }
        case "button": if model.menuOn { hasButton.wrappedValue.toggle() }
        case "finder": if !model.finderAllowed { allowFinder() }
        case "rename": if model.canRename { renames.toggle() } else { allowRenaming() }
        case "login": model.login == .requiresApproval ? SMAppService.openSystemSettingsLoginItems() : (opensAtLogin.wrappedValue.toggle())
        case "uninstall": model.uninstall()
        default: NSApp.terminate(nil)
        }
    }

    private func record() {
        guard recorder == nil else { return stop() }
        model.delegate.pauseShortcut()  // so the current shortcut can be pressed too
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let new = Shortcut(event) {
                stop()
                model.set(new)
            } else if event.keyCode == 53 { stop() } else { NSSound.beep() }
            return nil
        }
    }

    private func stop() {
        guard let recorder else { return }
        NSEvent.removeMonitor(recorder)
        self.recorder = nil
        model.delegate.registerShortcut()
    }
}

private struct TypesPane: View {
    @State private var order = Prefs.order
    @State private var on = Set(fileTypes.filter(Prefs.isOn).map(\.id))

    var body: some View {
        KeyRows(ids: order.map(\.id), press: toggle, move: { id, step in move(id, by: step) }) { focus in
            Section {
                ForEach(order) { type in
                    Toggle(isOn: Binding { on.contains(type.id) } set: { _ in toggle(type.id) }) {
                        HStack {
                            Image(nsImage: icon(type) ?? NSImage()).resizable().scaledToFit().frame(width: 20, height: 20)
                            Text(type.title)
                            Spacer()
                            Text(shortcut(type)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .row(type.id, focus)
                    .draggable(type.id)
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first, let from = order.firstIndex(where: { $0.id == id }),
                              let to = order.firstIndex(where: { $0.id == type.id }) else { return false }
                        move(id, by: to - from)
                        return true
                    }
                }
            } header: {
                Text("Drag to reorder, or press ⌥↑ or ⌥↓.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func shortcut(_ type: FileType) -> String {
        let index = order.filter { on.contains($0.id) }.firstIndex { $0.id == type.id }
        let digit = index.map(shortcutDigit) ?? ""
        return digit.isEmpty ? "" : "⌘" + digit
    }

    private func move(_ id: String, by step: Int) {
        guard let from = order.firstIndex(where: { $0.id == id }), order.indices.contains(from + step) else { return }
        order.insert(order.remove(at: from), at: from + step)
        Prefs.order = order
    }

    private func toggle(_ id: String) {
        guard let type = fileTypes.first(where: { $0.id == id }) else { return }
        on.formSymmetricDifference([id])
        Prefs.store.set(on.contains(id), forKey: Prefs.key(type))
    }
}

private struct ActionsPane: View {
    @ObservedObject var model: SettingsModel
    @State private var on = Set(fileActions.filter(Prefs.isOn).map(\.id))
    private let switches = fileActions.filter { !$0.isService }

    var body: some View {
        KeyRows(ids: ["menu"] + switches.map(\.id), press: toggle) { focus in
            Section { MenuRow(model: model).row("menu", focus) }
            Section {
                ForEach(switches) { action in
                    Toggle(isOn: Binding { on.contains(action.id) } set: { _ in toggle(action.id) }) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(action.title)
                                Text(action.summary).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !action.key.isEmpty { Text("⌘" + action.key.uppercased()).foregroundStyle(.secondary) }
                        }
                    }
                    .row(action.id, focus)
                }
            } footer: {
                Text("Finder hides this menu in iCloud Drive and other cloud folders. There, right-click a file and choose New File Maker…, use the toolbar button, or press \(model.shortcut.label). Copy Full Path and, on Markdown files, Convert to iPad PDF are items of their own, everywhere.").foregroundStyle(.secondary)
            }
        }
    }

    private func toggle(_ id: String) {
        if id == "menu" { return model.menuOn ? () : model.turnOnMenu() }
        guard let action = fileActions.first(where: { $0.id == id }) else { return }
        on.formSymmetricDifference([id])
        Prefs.store.set(on.contains(id), forKey: Prefs.key(action))
    }
}

private struct TemplatesPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            KeyRows(ids: model.files.map(\.path), press: { NSWorkspace.shared.open(URL(filePath: $0)) }, delete: remove) { focus in
                Section {
                    ForEach(model.files, id: \.path) { file in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 20, height: 20)
                            Text(file.lastPathComponent)
                            Spacer()
                            Button("Move to Trash", systemImage: "trash") { remove(file.path) }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Move to Trash")
                        }
                        .row(file.path, focus)
                    }
                    if model.files.isEmpty { Text("Add a file and the menu can make copies of it.").foregroundStyle(.secondary) }
                    if let error = model.templateError { Text(error).foregroundStyle(.red) }
                } footer: {
                    HStack {
                        Button("Open Folder  ⌘O", action: openTemplatesFolder).keyboardShortcut("o")
                        Spacer()
                        Button("Add Files…  ⌘N", action: add).keyboardShortcut("n")
                    }
                }
            }
            if let last = model.trashed.last {  // below the list, so a long one can't hide it
                LabeledContent("“\(short(last.from.lastPathComponent))” is in the Trash") {
                    Button("Undo  ⌘Z", action: undo).keyboardShortcut("z")
                }
                .padding(.horizontal, 24).padding(.bottom, 16)
            }
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { model.attempt(\.templateError) { try addTemplates(panel.urls) } }
    }

    private func remove(_ path: String) {
        model.attempt(\.templateError) {
            let file = URL(filePath: path)
            model.trashed.append((file, try trashTemplate(file)))
        }
    }

    private func undo() {
        model.attempt(\.templateError) {
            guard let last = model.trashed.popLast() else { return }
            let name = last.from.deletingPathExtension().lastPathComponent  // numbered if the name was taken since
            try FileManager.default.moveItem(at: last.to, to: uniqueURL(in: last.from.deletingLastPathComponent(), name: name, ext: last.from.pathExtension))
        }
    }
}

private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

@MainActor final class SettingsWindowController: NSWindowController {
    private let model: SettingsModel
    private let tabs = NSTabViewController()
    private var timer: Timer?

    init(delegate: AppDelegate) {
        model = SettingsModel(delegate: delegate)
        tabs.tabStyle = .toolbar
        for pane in Pane.allCases {
            let view: AnyView = switch pane {
            case .general: AnyView(GeneralPane(model: model))
            case .types: AnyView(TypesPane())
            case .actions: AnyView(ActionsPane(model: model))
            case .templates: AnyView(TemplatesPane(model: model))
            }
            let host = NSHostingController(rootView: view.frame(width: 420, height: 480))  // one size, so the window doesn't jump
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        let window = SettingsWindow(contentViewController: tabs)
        window.toolbarStyle = .preference
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refresh() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.timer?.invalidate()
                self?.timer = nil
                delegate.goBack()
            }
        }
        NSApp.mainMenu = mainMenu()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // On the last pane used, unless one is named.
    func show(_ pane: Pane? = nil) {
        let last = Prefs.store.integer(forKey: "settingsPane")
        select(pane ?? Pane(rawValue: last) ?? .general)
        model.refresh()
        // Follows what is changed in Finder and System Settings while the window is open.
        timer = timer ?? Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refresh() }
        }
        if window?.isVisible == false { window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func select(_ pane: Pane) {
        tabs.selectedTabViewItemIndex = pane.rawValue
        Prefs.store.set(pane.rawValue, forKey: "settingsPane")
    }

    // Never seen (the app has no menu bar), but its shortcuts work while the window is open.
    private func mainMenu() -> NSMenu {
        let menu = NSMenu(), main = NSMenu(), item = NSMenuItem()
        for pane in Pane.allCases {
            let entry = NSMenuItem(title: pane.title, action: #selector(pick), keyEquivalent: "\(pane.rawValue + 1)")
            (entry.target, entry.tag) = (self, pane.rawValue)
            menu.addItem(entry)
        }
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        menu.addItem(withTitle: "Quit New File Maker", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.submenu = menu
        main.addItem(item)
        return main
    }

    @objc private func pick(_ item: NSMenuItem) { select(Pane(rawValue: item.tag) ?? .general) }
}
