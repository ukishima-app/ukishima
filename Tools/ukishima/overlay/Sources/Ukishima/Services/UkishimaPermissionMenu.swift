// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import ApplicationServices

/// macOS lists an app under Automation only after it has asked once, so
/// the settings page alone cannot grant Finder automation. This menu entry
/// asks, and macOS shows its own prompt.
@MainActor
final class UkishimaPermissionMenu: NSObject {
    static let shared = UkishimaPermissionMenu()

    /// The entry while Finder automation is not granted yet; nil once it is.
    func finderItem() -> NSMenuItem? {
        guard Self.finderStatus(ask: false) != noErr else { return nil }
        let item = NSMenuItem(title: "Finder-Automation erlauben …", action: #selector(askFinder), keyEquivalent: "")
        item.target = self
        item.toolTip = "Für Schnellaktionen und das Deinstallationsprogramm."
        return item
    }

    @objc private func askFinder() {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = Self.finderStatus(ask: true)
            DispatchQueue.main.async {
                // Refused earlier: macOS does not ask twice, the switch is in Settings.
                if status == OSStatus(errAEEventNotPermitted) { Permissions.shared.openAutomationSettings() }
            }
        }
    }

    nonisolated private static func finderStatus(ask: Bool) -> OSStatus {
        var descriptor = AEAddressDesc()
        let bundleID = "com.apple.finder"
        let created = bundleID.withCString { pointer in
            AECreateDesc(typeApplicationBundleID, pointer, bundleID.utf8.count, &descriptor)
        }
        guard created == noErr else { return OSStatus(created) }
        defer { AEDisposeDesc(&descriptor) }
        return AEDeterminePermissionToAutomateTarget(&descriptor, typeWildCard, typeWildCard, ask)
    }
}
