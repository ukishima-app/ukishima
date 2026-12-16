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
    /// The one app shown above the dock, opened from its mini widget.
    private var overlay: (id: String, panel: UkishimaAppOverlayPanel)?
    /// A click on the mini widget first takes the focus from the panel and closes it;
    /// that same click must not open it again.
    private var lastClosed: (id: String, at: Date)?
    private static let fallbackSize = NSSize(width: 960, height: 680)

    func open(_ app: UkishimaWidget) {
        if overlay?.id == app.id { closeOverlay() }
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

    func isOpen(_ id: String) -> Bool { windows[id] != nil || overlay?.id == id }

    /// Before an app is removed or replaced by a new version.
    func close(id: String) {
        windows[id]?.close()
        if overlay?.id == id { closeOverlay() }
    }

    // MARK: In the dock

    /// The dock window the pointer is over: the overlay opens next to it.
    static func dockWindowUnderPointer() -> NSWindow? {
        let point = NSEvent.mouseLocation
        return NSApp.windows.first { window in
            window.isVisible && !(window is UkishimaAppOverlayPanel) && window.frame.contains(point)
                && window.level.rawValue >= Int(CGWindowLevelForKey(.dockWindow))
        }
    }

    static func dockID(_ appID: String) -> String { "web.\(appID).mini" }

    func isInDock(_ appID: String) -> Bool {
        let settings = UkishimaDockSettings.shared
        return NSScreen.screens.contains { settings.display(of: $0).widgets.contains(Self.dockID(appID)) }
    }

    /// Puts the app's mini widget into the dock of the main display.
    func addToDock(_ appID: String) {
        let settings = UkishimaDockSettings.shared
        let main = UkishimaDockScreens.mainID
        guard !settings.display(main).widgets.contains(Self.dockID(appID)) else { return }
        settings.toggleWidget(Self.dockID(appID), on: main)
    }

    private static let placedKey = "appMiniWidgetsPlaced"

    /// The mini widget comes with its app: every installed app's mini widget goes
    /// into the dock once. Taken out later, it stays out until the app is installed again.
    func placeMiniWidgets() {
        let defaults = UkishimaDockSettings.defaults
        var placed = Set(defaults.stringArray(forKey: Self.placedKey) ?? [])
        let apps = UkishimaWidgetStore.shared.apps.filter { $0.manifest.widget != nil }
        for app in apps where !placed.contains(app.id) {
            addToDock(app.id)
            placed.insert(app.id)
        }
        // Forget removed apps, so a new install brings the mini widget again.
        placed.formIntersection(UkishimaWidgetStore.shared.apps.map(\.id))
        defaults.set(Array(placed).sorted(), forKey: Self.placedKey)
    }

    /// Takes the mini widget out of every dock.
    func removeFromDock(_ appID: String) {
        let settings = UkishimaDockSettings.shared
        for screen in NSScreen.screens {
            let display = UkishimaDockSettings.displayID(screen)
            if settings.display(display).widgets.contains(Self.dockID(appID)) {
                settings.toggleWidget(Self.dockID(appID), on: display)
            }
        }
    }

    // MARK: Above the dock

    /// From the mini widget: the app opens above the dock, a second click closes it.
    /// A click elsewhere or Esc closes it too; an app open in its own window comes forward there.
    func toggleOverlay(_ app: UkishimaWidget, from anchor: NSWindow?) {
        if overlay?.id == app.id { closeOverlay(); return }
        if let lastClosed, lastClosed.id == app.id, Date().timeIntervalSince(lastClosed.at) < 0.4 { return }
        closeOverlay()
        if let window = windows[app.id] {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let panel = UkishimaAppOverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        let host = NSHostingController(rootView: UkishimaWidgetWebView(widget: app, isApp: true))
        host.sizingOptions = []
        panel.contentViewController = host
        // SwiftUI clipping does not reach the web view, so the layer rounds the corners.
        host.view.wantsLayer = true
        host.view.layer?.cornerRadius = 16
        host.view.layer?.cornerCurve = .continuous
        host.view.layer?.masksToBounds = true
        host.view.layer?.borderWidth = 0.5
        host.view.layer?.borderColor = NSColor.separatorColor.cgColor
        panel.onClose = { [weak self] in self?.closeOverlay() }

        let (frame, offset) = Self.overlayFrame(for: app, anchor: anchor)
        overlay = (app.id, panel)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(reduce ? frame : frame.offsetBy(dx: offset.width, dy: offset.height), display: false)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(frame, display: true)
        }
    }

    func closeOverlay() {
        guard let (id, panel) = overlay else { return }
        overlay = nil
        lastClosed = (id, Date())
        panel.onClose = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                panel.orderOut(nil)
                panel.contentViewController = nil
            }
        }
    }

    /// Next to the dock, on its side of the screen, and the starting offset towards it.
    private static func overlayFrame(for app: UkishimaWidget, anchor: NSWindow?) -> (NSRect, CGSize) {
        let screen = anchor?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let bounds = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        var size = app.manifest.window.flatMap { $0.count == 2 ? NSSize(width: $0[0], height: $0[1]) : nil }
            ?? NSSize(width: 720, height: 520)
        guard let dock = anchor?.frame else {
            size = NSSize(width: min(size.width, bounds.width), height: min(size.height, bounds.height))
            return (NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                           width: size.width, height: size.height), .zero)
        }
        let gap: CGFloat = 10, shift: CGFloat = 10
        let full = screen.frame
        let clampX = { (x: CGFloat, w: CGFloat) in min(max(x, bounds.minX), bounds.maxX - w) }
        let clampY = { (y: CGFloat, h: CGFloat) in min(max(y, bounds.minY), bounds.maxY - h) }
        if dock.width >= dock.height {
            let below = dock.midY < full.midY
            let room = below ? bounds.maxY - (dock.maxY + gap) : (dock.minY - gap) - bounds.minY
            size = NSSize(width: min(size.width, bounds.width), height: min(size.height, max(240, room)))
            let x = clampX(dock.midX - size.width / 2, size.width)
            let y = below ? dock.maxY + gap : dock.minY - gap - size.height
            return (NSRect(x: x, y: y, width: size.width, height: size.height),
                    CGSize(width: 0, height: below ? -shift : shift))
        }
        let left = dock.midX < full.midX
        let room = left ? bounds.maxX - (dock.maxX + gap) : (dock.minX - gap) - bounds.minX
        size = NSSize(width: min(size.width, max(280, room)), height: min(size.height, bounds.height))
        let x = left ? dock.maxX + gap : dock.minX - gap - size.width
        let y = clampY(dock.midY - size.height / 2, size.height)
        return (NSRect(x: x, y: y, width: size.width, height: size.height),
                CGSize(width: left ? -shift : shift, height: 0))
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

/// The panel above the dock: it takes typing without bringing Ukishima to the
/// front, and closes when it loses focus or on Esc, like a popover.
final class UkishimaAppOverlayPanel: NSPanel {
    var onClose: (@MainActor () -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    override func resignKey() {
        super.resignKey()
        onClose?()
    }
}
