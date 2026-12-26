import AppKit
import FinderSync

@objc(FinderMenu) final class FinderMenu: FIFinderSync {
    private var requests: [Request] = []
    private let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override init() {
        super.init()
        Prefs.store = UserDefaults(suiteName: "com.dulangaj.NewFileMaker")!
        FIFinderSyncController.default().directoryURLs = [URL(filePath: "/")]
    }

    override var toolbarItemName: String { "New File Maker" }
    override var toolbarItemToolTip: String { "New File Maker" }
    override var toolbarItemImage: NSImage { NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: "New File Maker")! }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        let finder = FIFinderSyncController.default()
        let selected = kind == .contextualMenuForContainer ? [] : finder.selectedItemURLs() ?? []
        let clicked = kind == .contextualMenuForSidebar ? finder.targetedURL().map { [$0] } ?? [] : selected
        var entries = menuEntries(clicked: clicked, folder: finder.targetedURL())
        requests = []
        let menu = NSMenu()
        if kind == .toolbarItemMenu {
            if !entries.isEmpty { entries.append(nil) }
            entries.append(Entry(title: "Settings…", icon: nil, request: Request("settings")))
        }
        for entry in entries {
            guard let entry else { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: entry.title, action: #selector(pick(_:)), keyEquivalent: "")
            item.tag = requests.count
            item.image = entry.icon
            item.image?.size = NSSize(width: 16, height: 16)
            requests.append(entry.request)
            menu.addItem(item)
        }
        if kind == .toolbarItemMenu || entries.isEmpty { return menu }
        let parent = NSMenu(), item = NSMenuItem(title: "New File Maker", action: nil, keyEquivalent: "")
        item.image = appIcon()
        item.submenu = menu
        parent.addItem(item)
        return parent
    }

    private func appIcon() -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: app.path)
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    @objc func pick(_ item: NSMenuItem) {
        guard requests.indices.contains(item.tag), let token = Prefs.store.string(forKey: Request.tokenKey) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false  // Finder keeps the keyboard, for ⌘V and the like
        NSWorkspace.shared.open([requests[item.tag].url(token: token)], withApplicationAt: app, configuration: configuration)
    }
}
