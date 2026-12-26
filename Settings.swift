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
    @Published var menuOn = FinderExtension.isOn
    @Published var buttonOn = FinderExtension.hasButton
    @Published var error: String?
    @Published var finderBusy = false

    init(delegate: AppDelegate) { self.delegate = delegate }

    func refresh() {
        canRename = AXIsProcessTrusted()
        login = SMAppService.mainApp.status
        files = templates()
        (menuOn, buttonOn) = (FinderExtension.isOn, FinderExtension.hasButton)
    }

    // Also swaps a button dragged in by hand for the extension's own.
    func turnOnMenu() {
        Task {
            await FinderExtension.turnOn()
            for _ in 1...5 {
                refresh()
                if menuOn { break }
                try? await Task.sleep(for: .seconds(1))
            }
            if menuOn && FinderExtension.hasDraggedButton { setButton(true) }
        }
    }

    func setButton(_ on: Bool) {
        (buttonOn, finderBusy) = (on, false)
        Task {
            finderBusy = !(await FinderExtension.setButton(on))
            try? await Task.sleep(for: .seconds(1))
            refresh()
            delegate.showSettings()
        }
    }

    func attempt(_ work: () throws -> Void) {
        do { try work(); error = nil } catch { self.error = error.localizedDescription }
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
        .onAppear { focus = ids.first }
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

private struct MenuOffRow: View {
    let model: SettingsModel

    var body: some View {
        LabeledContent {
            Button("Turn On", action: model.turnOnMenu).buttonStyle(.borderedProminent)
        } label: {
            Label("The Finder menu is off", systemImage: "exclamationmark.triangle.fill")
        }
    }
}

private struct GeneralPane: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(Prefs.renameKey) private var renames = true
    @State private var recorder: Any?

    private var opensAtLogin: Binding<Bool> {
        Binding { model.login == .enabled } set: { on in
            model.attempt { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        }
    }

    private var hasButton: Binding<Bool> { Binding { model.buttonOn } set: { model.setButton($0) } }

    private var renaming: Binding<Bool> {
        Binding { renames && model.canRename } set: { on in
            renames = on
            if on && !model.canRename { askForAccessibility() }
        }
    }

    var body: some View {
        KeyRows(ids: (model.menuOn ? ["button"] : ["menu"]) + ["shortcut", "rename", "login"], press: press) { focus in
            Section("Finder") {
                if !model.menuOn { MenuOffRow(model: model).row("menu", focus) }
                Toggle(isOn: hasButton) {
                    Text("Button in Finder toolbar")
                    Text(model.finderBusy ? "Finder is busy, so nothing changed. Try again when it has finished." : "Changing this restarts Finder")
                        .foregroundStyle(.secondary)
                }
                .disabled(!model.menuOn).row("button", focus)
            }
            Section {
                LabeledContent("Shortcut") {
                    Button(recorder == nil ? model.shortcut.label : "Press keys…") { record() }
                }
                .row("shortcut", focus)
            } footer: {
                Text("Opens the menu in Finder. In Mail, saves the selected emails as PDFs.").foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: renaming) {
                    Text("Name new files right away")
                    if !model.canRename { Text("Turning this on asks for permission").foregroundStyle(.secondary) }
                }
                .row("rename", focus)
            }
            Section {
                Toggle("Open at login", isOn: opensAtLogin).row("login", focus)
                if model.login == .requiresApproval {
                    Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error = model.error { Text(error).foregroundStyle(.red) }
            } footer: {
                Text("In this window, ⌘1 to ⌘4 switch tabs, ↑ and ↓ move, and Space changes a setting.").foregroundStyle(.secondary)
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func press(_ id: String) {
        switch id {
        case "shortcut": record()
        case "menu": model.turnOnMenu()
        case "button": if model.menuOn { hasButton.wrappedValue.toggle() }
        case "rename": renaming.wrappedValue.toggle()
        default: opensAtLogin.wrappedValue.toggle()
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
                            Image(nsImage: icon(type)).resizable().frame(width: 20, height: 20)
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
                Text("Drag, or press ⌥↑ and ⌥↓, to choose which gets ⌘1.").font(.callout).foregroundStyle(.secondary)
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

    var body: some View {
        KeyRows(ids: (model.menuOn ? [] : ["menu"]) + fileActions.map(\.id), press: toggle) { focus in
            if !model.menuOn {
                Section { MenuOffRow(model: model).row("menu", focus) }
            }
            Section {
                ForEach(fileActions) { action in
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
                Text("These show when you right-click in Finder and choose New File Maker, and when you press \(model.shortcut.label).\n\nFinder hides the right-click menu in iCloud Drive and other cloud folders.").foregroundStyle(.secondary)
            }
        }
    }

    private func toggle(_ id: String) {
        if id == "menu" { return model.turnOnMenu() }
        guard let action = fileActions.first(where: { $0.id == id }) else { return }
        on.formSymmetricDifference([id])
        Prefs.store.set(on.contains(id), forKey: Prefs.key(action))
    }
}

private struct TemplatesPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        KeyRows(ids: model.files.map(\.path), press: { NSWorkspace.shared.open(URL(filePath: $0)) }, delete: remove) { focus in
            Section {
                ForEach(model.files, id: \.path) { file in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 20, height: 20)
                        Text(file.lastPathComponent)
                        Spacer()
                        Button("Move to Trash", systemImage: "minus.circle") { remove(file.path) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                    .row(file.path, focus)
                }
                if model.files.isEmpty { Text("Add a file and the menu can make copies of it.").foregroundStyle(.secondary) }
                if let error = model.error { Text(error).foregroundStyle(.red) }
            } footer: {
                HStack {
                    Button("Open Folder  ⌘O", action: openTemplatesFolder).keyboardShortcut("o")
                    Spacer()
                    Button("Add Files…  ⌘N", action: add).keyboardShortcut("n")
                }
            }
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { model.attempt { try addTemplates(panel.urls) } }
    }

    private func remove(_ path: String) {
        model.attempt { try trashTemplate(URL(filePath: path)) }
    }
}

private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

@MainActor final class SettingsWindowController: NSWindowController {
    private let model: SettingsModel
    private let tabs = NSTabViewController()

    func turnOnMenu() { model.turnOnMenu() }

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
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { delegate.goBack() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // On the last pane used, unless one is named.
    func show(_ pane: Pane? = nil) {
        let last = Prefs.store.integer(forKey: "settingsPane")
        select(pane ?? Pane(rawValue: last) ?? .general)
        model.refresh()
        if window?.isVisible == false { window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func select(_ pane: Pane) {
        tabs.selectedTabViewItemIndex = pane.rawValue
        Prefs.store.set(pane.rawValue, forKey: "settingsPane")
    }

    // Never seen (the app has no menu bar), but its shortcuts work while the window is open.
    func mainMenu() -> NSMenu {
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
