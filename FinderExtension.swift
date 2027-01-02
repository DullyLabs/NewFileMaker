import AppKit
import FinderSync

enum FinderExtension {
    static let id = "com.dulangaj.NewFileMaker.Menu"
    private static let finder = "com.apple.finder" as CFString, toolbarKey = "NSToolbar Configuration Browser" as CFString
    private static let items = "TB Item Identifiers", plists = "TB Item Plists"

    // Whether the menu sent this event, going by the sender macOS recorded and its signature.
    static func sent(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let sender = event?.attributeDescriptor(forKeyword: AEKeyword(keySenderAuditTokenAttr))?.data else { return false }
        return isMenu(sender)
    }

    static func isMenu(_ auditToken: Data) -> Bool {
        var code: SecCode?, menu: SecRequirement?
        SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: auditToken] as CFDictionary, [], &code)
        SecRequirementCreateWithString("anchor apple generic and certificate leaf[subject.OU] = \"2XV54UZZ96\" and identifier \"\(id)\"" as CFString, [], &menu)
        guard let code, let menu else { return false }
        return SecCodeCheckValidity(code, [], menu) == errSecSuccess
    }

    static var isOn: Bool { FIFinderSyncController.isExtensionEnabled }

    @discardableResult private static func pluginkit(_ arguments: String...) -> String {
        let process = Process(), output = Pipe()
        (process.executableURL, process.arguments, process.standardOutput) = (URL(filePath: "/usr/bin/pluginkit"), arguments, output)
        guard (try? process.run()) != nil else { return "" }
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    static func turnOn() async {
        let appex = Bundle.main.builtInPlugInsURL!.appending(path: "NewFileMakerMenu.appex").path
        pluginkit("-a", appex)
        // Right after the first -a, pluginkit can take some seconds to accept this.
        for _ in 1...20 {
            pluginkit("-e", "use", "-i", id)
            // isOn is always false in the process build.sh starts, so pluginkit is asked too.
            let listed = pluginkit("-m", "-v", "-i", id)
            if isOn || listed.hasPrefix("+") && listed.contains(appex) { return }
            try? await Task.sleep(for: .milliseconds(500))
        }
        FIFinderSyncController.showExtensionManagementInterface()
    }

    static func turnOff() { pluginkit("-e", "ignore", "-i", id) }

    private static var toolbar: [String: Any] {
        CFPreferencesAppSynchronize(finder)
        return CFPreferencesCopyAppValue(toolbarKey, finder) as? [String: Any] ?? [:]
    }

    static var hasButton: Bool { (toolbar[items] as? [String])?.contains(id) == true }

    // The button dragged in by hand, from before the extension had its own.
    static var hasDraggedButton: Bool { (toolbar[plists] as? [String: Any])?.values.contains(where: isOurApp) == true }

    private static func isOurApp(_ extra: Any) -> Bool {
        ((extra as? [String: Any])?["_CFURLAliasData"] as? Data)?.range(of: Data("NewFileMaker.app".utf8)) != nil
    }

    // Finder writes its toolbar back as it quits, so the change goes in between.
    @MainActor static func setButton(_ on: Bool, meanwhile: () -> Void = {}) async -> Bool {
        await restartFinder {
            CFPreferencesSetAppValue(toolbarKey, toolbarConfiguration(toolbar, button: on) as CFDictionary, finder)
            CFPreferencesAppSynchronize(finder)
            meanwhile()
        }
    }

    // false if Finder wouldn't quit, and then nothing changed.
    // Decision: Finder is asked to quit, never forced: forcing it abandons a copy in progress.
    @MainActor static func restartFinder(meanwhile: () -> Void = {}) async -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        for app in running { app.terminate() }
        let deadline = Date.now + 10
        while !running.allSatisfy(\.isTerminated) {
            if .now > deadline { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        meanwhile()
        let quietly = NSWorkspace.OpenConfiguration()
        (quietly.activates, quietly.promptsUserIfNeeded) = (false, false)
        // Right after it quits, opening can still find the old Finder and fail.
        for _ in 1...5 {
            try? await Task.sleep(for: .seconds(1))
            if (try? await NSWorkspace.shared.openApplication(at: URL(filePath: "/System/Library/CoreServices/Finder.app"), configuration: quietly)) != nil { break }
        }
        return true
    }

    static func toolbarConfiguration(_ old: [String: Any], button on: Bool) -> [String: Any] {
        let ids = old[items] as? [String] ?? old["TB Default Item Identifiers"] as? [String]
            ?? ["com.apple.finder.BACK", "com.apple.finder.SWCH", "NSToolbarSpaceItem", "com.apple.finder.ARNG", "NSToolbarSpaceItem",
                "com.apple.finder.SHAR", "com.apple.finder.LABL", "com.apple.finder.ACTN", "NSToolbarSpaceItem", "com.apple.finder.SRCH"]
        let extras = old[plists] as? [String: Any] ?? [:]
        var kept = ids.enumerated().map { (id: $0.element, extra: extras[String($0.offset)]) }
        kept.removeAll { item in item.id == id || item.extra.map(isOurApp) == true }
        if on { kept.insert((id, nil), at: kept.firstIndex { $0.id == "com.apple.finder.SRCH" } ?? kept.count) }
        var new = old
        new[items] = kept.map(\.id)
        new[plists] = Dictionary(uniqueKeysWithValues: kept.enumerated().compactMap { index, item in item.extra.map { (String(index), $0) } })
        return new
    }
}
