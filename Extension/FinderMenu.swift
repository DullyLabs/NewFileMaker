import AppKit
import FinderSync

@objc(FinderMenu) final class FinderMenu: FIFinderSync {
    private var requests: [Request] = []
    private let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override init() {
        super.init()
        Prefs.store = UserDefaults(suiteName: "com.dulangaj.NewFileMaker")!
        watch()
        for change in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in self?.watch() }
        }
    }

    // "/" doesn't reach into other disks, so each one is named.
    private func watch() {
        let disks = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
        FIFinderSyncController.default().directoryURLs = Set(disks + [URL(filePath: "/")])
    }

    override var toolbarItemName: String { "New File Maker" }
    override var toolbarItemToolTip: String { "New File Maker" }
    override var toolbarItemImage: NSImage { NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: "New File Maker")! }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        let finder = FIFinderSyncController.default()
        let selected = kind == .contextualMenuForContainer ? [] : finder.selectedItemURLs() ?? []
        let clicked = kind == .contextualMenuForSidebar ? finder.targetedURL().map { [$0] } ?? [] : selected
        let shown = finder.targetedURL().flatMap { $0.path.isEmpty ? nil : $0 }
        // Recents, searches and cloud folders give no folder here; the app asks Finder for it once an item is picked.
        let asksFinder = kind == .toolbarItemMenu && clicked.isEmpty && shown == nil
        // Beside files, the Services are items of their own.
        var entries = menuEntries(clicked: clicked, folder: shown, asksFinder: asksFinder, withServices: kind != .contextualMenuForItems)
        requests = []
        let menu = NSMenu()
        menu.autoenablesItems = false
        if kind == .toolbarItemMenu {
            if !entries.isEmpty { entries.append(nil) }
            entries.append(Entry(title: "Settings…", icon: symbol("gearshape"), request: Request("settings")))
        }
        for entry in entries { menu.addItem(entry.map(menuItem) ?? .separator()) }
        if kind == .toolbarItemMenu { return menu }
        let parent = NSMenu()
        // Also on top here, as Finder can tuck its Service into a submenu.
        if kind == .contextualMenuForItems, let convert = entry(for: convertAction, clicked: clicked) { parent.addItem(menuItem(convert)) }
        if entries.isEmpty { return parent }
        let item = NSMenuItem(title: "New File Maker", action: nil, keyEquivalent: "")
        item.image = fileIcon(app)
        item.submenu = menu
        parent.addItem(item)
        return parent
    }

    private func menuItem(_ entry: Entry) -> NSMenuItem {
        let item = NSMenuItem(title: entry.title, action: #selector(pick(_:)), keyEquivalent: "")
        item.image = entry.icon
        if let request = entry.request {
            item.tag = requests.count
            requests.append(request)
        } else {
            (item.action, item.isEnabled) = (nil, false)
        }
        return item
    }

    @objc func pick(_ item: NSMenuItem) {
        guard requests.indices.contains(item.tag), let token = Prefs.store.string(forKey: Request.tokenKey) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false  // Finder keeps the keyboard, for ⌘V and the like
        NSWorkspace.shared.open([requests[item.tag].url(token: token)], withApplicationAt: app, configuration: configuration)
    }
}
