// Opening Skelf at login.
//
// macOS keeps one login item per bundle identifier and remembers the signature of the copy that made
// it. Skelf is signed ad hoc, so every build has another signature, and a copy in another folder than
// the remembered one is refused ("Operation not permitted") until the old item is off the list.

import AppKit
import ServiceManagement

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Turns opening at login on or off, and returns whether it's on now.
    static func set(_ on: Bool) -> Bool {
        let service = SMAppService.mainApp
        guard on else {
            try? service.unregister()
            return isOn
        }
        do { try service.register() } catch {
            removeOtherCopies()
            try? service.register()
        }
        // Turned off by the user in System Settings: only they can allow it again, there.
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        return isOn
    }

    /// Takes the other copies of Skelf off the login list. The list's calls are deprecated, but
    /// ServiceManagement has none for an item that another copy made.
    private static func removeOtherCopies() {
        guard let list = LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?
            .takeRetainedValue(),
              let items = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem]
        else { return }
        let quietly = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
        for item in items {
            let url = LSSharedFileListItemCopyResolvedURL(item, quietly, nil)?.takeRetainedValue() as URL?
            guard let url, Bundle(url: url)?.bundleIdentifier == Bundle.main.bundleIdentifier else { continue }
            LSSharedFileListItemRemove(list, item)
        }
    }
}
