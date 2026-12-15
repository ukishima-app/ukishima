// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Web apps from Ichiba, each in its own window. The app runs with the same
/// limits as a widget: only its own folder, the network only to the hosts in
/// its manifest, data only through host.storage. Opening an app that is
/// already open brings its window forward.
@MainActor
final class UkishimaWebAppWindows: NSObject, NSWindowDelegate, NSMenuDelegate {
    static let shared = UkishimaWebAppWindows()

    private var windows: [String: NSWindow] = [:]
    private static let fallbackSize = NSSize(width: 960, height: 680)

    func open(_ app: UkishimaWidget) {
        if windows.isEmpty { WindowActivationPolicy.retain() }
        let window = windows[app.id] ?? makeWindow(app)
        windows[app.id] = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func open(id: String) {
        UkishimaWidgetStore.shared.reload()
        guard let app = UkishimaWidgetStore.shared.apps.first(where: { $0.id == id }) else { return }
        open(app)
    }

    func isOpen(_ id: String) -> Bool { windows[id] != nil }

    /// Before an app is removed or replaced by a new version.
    func close(id: String) {
        windows[id]?.close()
    }

    private func makeWindow(_ app: UkishimaWidget) -> NSWindow {
        let size = app.manifest.window.flatMap { values -> NSSize? in
            guard values.count == 2 else { return nil }
            return NSSize(width: min(max(values[0], 400), 2400), height: min(max(values[1], 300), 1600))
        } ?? Self.fallbackSize
        let host = NSHostingController(rootView: UkishimaWidgetWebView(widget: app, isApp: true)
            .frame(minWidth: 400, minHeight: 300))
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = app.manifest.name
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.center()
        // Where the person last left it wins over the centered start.
        window.setFrameAutosaveName("ukishima.app.\(app.id)")
        return window
    }

    /// "Apps" in the menu bar menu: every installed app, read fresh each time the menu opens.
    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Apps", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Apps")
        menu.delegate = self
        item.submenu = menu
        return item
    }

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            menu.removeAllItems()
            UkishimaWidgetStore.shared.reload()
            for app in UkishimaWidgetStore.shared.apps {
                menu.addItem(UkishimaClosureMenuItem(app.manifest.name) { UkishimaWebAppWindows.shared.open(app) })
            }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(UkishimaClosureMenuItem("Apps im Ichiba …") { IchibaWindowController.shared.show(tab: .apps) })
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let id = windows.first(where: { $0.value === window })?.key else { return }
        window.contentViewController = nil
        windows[id] = nil
        if windows.isEmpty { WindowActivationPolicy.release() }
    }
}
