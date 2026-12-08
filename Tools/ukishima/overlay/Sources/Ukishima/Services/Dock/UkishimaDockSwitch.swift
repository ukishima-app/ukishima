// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit

/// Switches between the Ukishima dock and the system dock. In the system
/// dock the switch back is Ukishima's own icon: a click on it opens the app
/// again, and that reopen brings the Ukishima dock back.
@MainActor
enum UkishimaDockSwitch {
    private static let modeKey = "systemDockMode"
    private static let addedIconKey = "systemDockIconAdded"
    private static let domain = "com.apple.dock" as CFString
    private static let appsKey = "persistent-apps" as CFString

    /// The person switched to the system dock and has not switched back yet.
    static var inSystemDock: Bool { UkishimaDockSettings.defaults.bool(forKey: modeKey) }

    static func toSystemDock() {
        let defaults = UkishimaDockSettings.defaults
        defaults.set(true, forKey: modeKey)
        if addIconToSystemDock() { defaults.set(true, forKey: addedIconKey) }
        UkishimaDockSettings.shared.enabled = false
        UkishimaSystemDock.restartIfPending()
    }

    static func toUkishimaDock() {
        let defaults = UkishimaDockSettings.defaults
        defaults.set(false, forKey: modeKey)
        if defaults.bool(forKey: addedIconKey) {
            removeIconFromSystemDock()
            defaults.removeObject(forKey: addedIconKey)
        }
        UkishimaDockSettings.shared.enabled = true
        UkishimaSystemDock.restartIfPending()
    }

    /// Called when the app is opened again while it runs. Returns whether the
    /// reopen was the switch back from the system dock.
    static func handleReopen() -> Bool {
        guard inSystemDock else { return false }
        toUkishimaDock()
        return true
    }

    // MARK: - The icon in the system dock

    private static var appURL: URL { Bundle.main.bundleURL }

    private static func tiles() -> [[String: Any]] {
        (CFPreferencesCopyAppValue(appsKey, domain) as? [[String: Any]]) ?? []
    }

    private static func isOurs(_ tile: [String: Any]) -> Bool {
        guard let data = tile["tile-data"] as? [String: Any] else { return false }
        if let id = data["bundle-identifier"] as? String, id == Bundle.main.bundleIdentifier { return true }
        let url = (data["file-data"] as? [String: Any])?["_CFURLString"] as? String
        return url.flatMap(URL.init(string:))?.standardizedFileURL.path == appURL.standardizedFileURL.path
    }

    /// Adds Ukishima's icon to the system dock. Returns false when it was already there.
    private static func addIconToSystemDock() -> Bool {
        var list = tiles()
        guard !list.contains(where: isOurs) else { return false }
        list.append([
            "tile-type": "file-tile",
            "tile-data": [
                "bundle-identifier": Bundle.main.bundleIdentifier ?? "",
                "file-label": "Ukishima",
                "file-data": ["_CFURLString": appURL.absoluteString, "_CFURLStringType": 15],
            ] as [String: Any],
        ])
        write(list)
        return true
    }

    private static func removeIconFromSystemDock() {
        let list = tiles()
        let kept = list.filter { !isOurs($0) }
        guard kept.count != list.count else { return }
        write(kept)
    }

    private static func write(_ list: [[String: Any]]) {
        CFPreferencesSetAppValue(appsKey, list as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
        UkishimaSystemDock.needsRestart = true
    }
}
