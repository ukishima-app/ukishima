// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import ApplicationServices
import Combine

/// The numbers apps put on their icons ("3" unread messages), read from the
/// system dock, which keeps them even while it is hidden.
@MainActor
final class UkishimaDockBadges: ObservableObject {
    static let shared = UkishimaDockBadges()

    /// Badge text per bundle ID, only for apps that show one.
    @Published private(set) var labels: [String: String] = [:]

    private var timer: Timer?
    private var bundleIDs: [String: String] = [:]

    private init() {}

    func label(for bundleID: String) -> String? { labels[bundleID] }

    /// Starts or stops reading, as the setting says.
    func update(enabled: Bool) {
        if enabled {
            guard timer == nil else { return }
            refresh()
            let timer = Timer(timeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { UkishimaDockBadges.shared.refresh() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            timer?.invalidate()
            timer = nil
            if !labels.isEmpty { labels = [:] }
        }
    }

    func refresh() {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else {
            if !labels.isEmpty { labels = [:] }
            return
        }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        var found: [String: String] = [:]
        for list in Self.children(of: root) {
            for item in Self.children(of: list) {
                guard let label = Self.string("AXStatusLabel", of: item), !label.isEmpty,
                      let url = Self.url(of: item), let id = bundleID(at: url) else { continue }
                found[id] = label
            }
        }
        if found != labels { labels = found }
    }

    private func bundleID(at url: URL) -> String? {
        if let id = bundleIDs[url.path] { return id }
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        bundleIDs[url.path] = id
        return id
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success
        else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func string(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func url(of element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == CFURLGetTypeID() else { return nil }
        return (value as! CFURL) as URL
    }
}
