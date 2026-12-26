import AppKit
import UniformTypeIdentifiers

// What can be done to files selected in Finder: from its right-click menu (a service, see NSServices in build.sh)
// and from New File Maker's own menu, so it works from the keyboard too.
struct FileAction: Identifiable {
    let title: String, summary: String, symbol: String, message: String
    var key = ""  // ⌘ shortcut in New File Maker's menu; empty leaves it out of there
    var onByDefault = false
    var accepts = "public.item"  // the type of file it works on
    var id: String { message }

    func takes(_ file: URL) -> Bool {
        guard accepts != "public.item", let wanted = UTType(accepts) else { return true }
        return UTType(filenameExtension: file.pathExtension)?.conforms(to: wanted) == true
    }
}

let fileActions: [FileAction] = [
    FileAction(title: "Copy Full Path", summary: "One path per line", symbol: "link", message: "copyPath", key: "c", onByDefault: true),
    FileAction(title: "Copy Name", summary: "One name per line", symbol: "textformat", message: "copyName", key: "n"),
    FileAction(title: "New File Here", summary: "Opens the menu for that folder", symbol: "doc.badge.plus", message: "newFileHere"),
    FileAction(title: "Add to Templates", summary: "Copies it into your templates", symbol: "square.on.square", message: "addToTemplates", key: "t"),
    FileAction(title: "Make Annotatable PDF", summary: "Markdown files, with room to write by hand", symbol: "applepencil.and.scribble", message: "annotatablePDF", key: "p", onByDefault: true, accepts: "net.daringfireball.markdown"),
]

func copyText(_ lines: [String]) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
}

// The folder a new file goes in when made from a right-clicked item: that folder, or the one the file is in.
func folder(for item: URL) -> URL {
    let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return values?.isDirectory == true && values?.isPackage != true ? item : item.deletingLastPathComponent()
}

// Turns the right-click items on or off where System Settings > Keyboard > Services keeps the same switches.
// At launch only new items are written, so a switch flipped there stays.
func syncServices(onlyNew: Bool = false) {
    let domain = "pbs" as CFString, key = "NSServicesStatus" as CFString
    CFPreferencesAppSynchronize(domain)
    let old = CFPreferencesCopyAppValue(key, domain) as? [String: Any] ?? [:]
    CFPreferencesSetAppValue(key, servicesStatus(old, onlyNew: onlyNew, isOn: Prefs.isOn) as CFDictionary, domain)
    CFPreferencesAppSynchronize(domain)
    NSUpdateDynamicServices()
}

// Keeps every other app's entry, and anything else (such as a shortcut) set on ours.
func servicesStatus(_ status: [String: Any], onlyNew: Bool = false, isOn: (FileAction) -> Bool) -> [String: Any] {
    var status = status
    for action in fileActions {
        let on = isOn(action), id = "com.dulangaj.NewFileMaker - \(action.title) - \(action.message)"
        if onlyNew && status[id] != nil { continue }
        var entry = status[id] as? [String: Any] ?? [:]
        entry["enabled_context_menu"] = on
        entry["enabled_services_menu"] = on
        entry["presentation_modes"] = ["ContextMenu": on, "ServicesMenu": on]
        status[id] = entry
    }
    return status
}
