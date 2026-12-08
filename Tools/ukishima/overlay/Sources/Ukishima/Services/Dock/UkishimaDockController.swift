// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Combine
import SwiftUI

enum UkishimaDockEdge: String, CaseIterable, Identifiable {
    case bottom, left, right
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bottom: return "Unten"
        case .left: return "Links"
        case .right: return "Rechts"
        }
    }
    var isVertical: Bool { self != .bottom }
}

/// Dock preferences, kept apart from the app's own preferences.
@MainActor
final class UkishimaDockSettings: ObservableObject {
    static let shared = UkishimaDockSettings()
    static let defaults = UserDefaults(suiteName: "de.jblab.ukishima.dock") ?? .standard
    static let defaultPinned = ["com.apple.finder", "com.apple.Safari", "com.apple.mail",
                                "com.apple.Notes", "com.apple.Terminal"]

    @Published var enabled: Bool {
        didSet { Self.defaults.set(enabled, forKey: "enabled"); UkishimaDockController.shared.apply() }
    }
    @Published var edge: UkishimaDockEdge {
        didSet { Self.defaults.set(edge.rawValue, forKey: "edge"); UkishimaDockController.shared.apply() }
    }
    @Published var autoHide: Bool {
        didSet { Self.defaults.set(autoHide, forKey: "autoHide"); UkishimaDockController.shared.apply() }
    }
    @Published var pinned: [String] {
        didSet { Self.defaults.set(pinned, forKey: "pinned") }
    }
    /// The display the dock shows on; nil is the main display.
    @Published var screenNumber: Int? {
        didSet { Self.defaults.set(screenNumber, forKey: "screen"); UkishimaDockController.shared.apply() }
    }

    private init() {
        let d = Self.defaults
        enabled = d.bool(forKey: "enabled")
        edge = UkishimaDockEdge(rawValue: d.string(forKey: "edge") ?? "") ?? .bottom
        autoHide = d.bool(forKey: "autoHide")
        pinned = d.stringArray(forKey: "pinned") ?? Self.defaultPinned
        // Through the wrapper: a plain assignment here would already run didSet.
        _screenNumber = Published(initialValue: d.object(forKey: "screen") as? Int)
    }

    func togglePin(_ bundleID: String) {
        if let index = pinned.firstIndex(of: bundleID) { pinned.remove(at: index) } else { pinned.append(bundleID) }
    }
}

/// While the Ukishima dock shows, the system dock hides itself; the
/// previous choice comes back when the Ukishima dock is turned off.
enum UkishimaSystemDock {
    private static let domain = "com.apple.dock" as CFString
    private static let key = "autohide" as CFString
    private static let savedKey = "systemDockAutohideBefore"

    static func hide() {
        let defaults = UkishimaDockSettings.defaults
        if defaults.object(forKey: savedKey) == nil {
            let current = (CFPreferencesCopyAppValue(key, domain) as? Bool) ?? false
            defaults.set(current, forKey: savedKey)
        }
        set(true)
    }

    static func restore() {
        let defaults = UkishimaDockSettings.defaults
        guard let before = defaults.object(forKey: savedKey) as? Bool else { return }
        defaults.removeObject(forKey: savedKey)
        set(before)
    }

    private static func set(_ autohide: Bool) {
        guard ((CFPreferencesCopyAppValue(key, domain) as? Bool) ?? false) != autohide else { return }
        CFPreferencesSetAppValue(key, autohide as CFBoolean, domain)
        CFPreferencesAppSynchronize(domain)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try? process.run()
    }
}

/// A panel that never takes focus from the app in front.
final class UkishimaDockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Shows the dock on the main display at the chosen edge.
@MainActor
final class UkishimaDockController: NSObject {
    static let shared = UkishimaDockController()

    private var panel: UkishimaDockPanel?
    private var contentSize = CGSize(width: 400, height: 76)
    private var screenObserver: NSObjectProtocol?
    private var hideTimer: Timer?
    private var shown = true
    private var lastNearEdge = Date.distantPast

    private static let margin: CGFloat = 8

    func start() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { UkishimaDockController.shared.place() }
            }
        apply()
    }

    func apply() {
        let settings = UkishimaDockSettings.shared
        guard settings.enabled else {
            hideTimer?.invalidate(); hideTimer = nil
            panel?.orderOut(nil)
            panel = nil
            UkishimaSystemDock.restore()
            return
        }
        UkishimaSystemDock.hide()
        if panel == nil { panel = makePanel() }
        panel?.contentView = NSHostingView(rootView: UkishimaDockView(edge: settings.edge) { size in
            UkishimaDockController.shared.resize(size)
        })
        shown = true
        place()
        panel?.alphaValue = 1
        panel?.orderFrontRegardless()
        hideTimer?.invalidate()
        hideTimer = nil
        if settings.autoHide {
            let timer = Timer(timeInterval: 0.15, repeats: true) { _ in
                MainActor.assumeIsolated { UkishimaDockController.shared.trackPointer() }
            }
            RunLoop.main.add(timer, forMode: .common)
            hideTimer = timer
        }
    }

    private func makePanel() -> UkishimaDockPanel {
        let panel = UkishimaDockPanel(contentRect: NSRect(origin: .zero, size: contentSize),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        return panel
    }

    fileprivate func resize(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != contentSize else { return }
        contentSize = size
        place()
    }

    /// The chosen display while it is connected, else the main display.
    private var screen: NSScreen? {
        if let number = UkishimaDockSettings.shared.screenNumber,
           let match = NSScreen.screens.first(where: { $0.ukishimaNumber == number }) { return match }
        return NSScreen.screens.first
    }

    private func frame(visible: Bool) -> NSRect? {
        guard let screen else { return nil }
        let area = screen.frame
        let menuBar = area.maxY - screen.visibleFrame.maxY
        let size = contentSize
        let inset = visible ? Self.margin : -size.width - 2
        switch UkishimaDockSettings.shared.edge {
        case .bottom:
            let y = visible ? area.minY + Self.margin : area.minY - size.height - 2
            return NSRect(x: area.midX - size.width / 2, y: y, width: size.width, height: size.height)
        case .left:
            let middle = area.minY + (area.height - menuBar) / 2
            return NSRect(x: area.minX + inset, y: middle - size.height / 2, width: size.width, height: size.height)
        case .right:
            let middle = area.minY + (area.height - menuBar) / 2
            let x = visible ? area.maxX - size.width - Self.margin : area.maxX + 2
            return NSRect(x: x, y: middle - size.height / 2, width: size.width, height: size.height)
        }
    }

    fileprivate func place() {
        guard let panel, let target = frame(visible: shown) else { return }
        panel.setFrame(target, display: true)
    }

    /// With automatic hiding, the dock comes back when the pointer reaches
    /// its edge and leaves shortly after the pointer moves away.
    private func trackPointer() {
        guard let panel, let screen else { return }
        let point = NSEvent.mouseLocation
        let area = screen.frame
        let atEdge: Bool
        switch UkishimaDockSettings.shared.edge {
        case .bottom: atEdge = point.y <= area.minY + 3 && area.minX...area.maxX ~= point.x
        case .left: atEdge = point.x <= area.minX + 3 && area.minY...area.maxY ~= point.y
        case .right: atEdge = point.x >= area.maxX - 3 && area.minY...area.maxY ~= point.y
        }
        let overDock = shown && panel.frame.insetBy(dx: -8, dy: -8).contains(point)
        if atEdge || overDock { lastNearEdge = Date() }
        let wantsShown = Date().timeIntervalSince(lastNearEdge) < 0.6
        guard wantsShown != shown else { return }
        shown = wantsShown
        guard let target = frame(visible: shown) else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(frame(visible: true) ?? target, display: true)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = shown ? 1 : 0
            }
        } else {
            panel.alphaValue = 1
            NSAnimationContext.runAnimationGroup { context in
                context.duration = shown ? 0.22 : 0.18
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
                panel.animator().setFrame(target, display: true)
            }
        }
    }
}

/// The Dock submenu in the menu bar menu.
@MainActor
final class UkishimaDockMenu: NSObject {
    static let shared = UkishimaDockMenu()

    func menuItem() -> NSMenuItem {
        let settings = UkishimaDockSettings.shared
        let item = NSMenuItem(title: "Dock", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        let show = NSMenuItem(title: "Ukishima-Dock anzeigen", action: #selector(toggleEnabled), keyEquivalent: "")
        show.target = self
        show.state = settings.enabled ? .on : .off
        show.toolTip = "Blendet dafür das System-Dock automatisch aus."
        menu.addItem(show)
        menu.addItem(.separator())
        for edge in UkishimaDockEdge.allCases {
            let entry = NSMenuItem(title: edge.title, action: #selector(chooseEdge(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = edge.rawValue
            entry.state = settings.edge == edge ? .on : .off
            entry.isEnabled = settings.enabled
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        let screens = NSMenuItem(title: "Bildschirm", action: nil, keyEquivalent: "")
        let screenMenu = NSMenu()
        let chosen = settings.screenNumber
        let connected = NSScreen.screens
        for (index, screen) in connected.enumerated() {
            let title = index == 0 ? "\(screen.localizedName) (Hauptbildschirm)" : screen.localizedName
            let entry = NSMenuItem(title: title, action: #selector(chooseScreen(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = screen.ukishimaNumber
            let isChosen = chosen == screen.ukishimaNumber
                || (index == 0 && !connected.contains { $0.ukishimaNumber == chosen })
            entry.state = isChosen ? .on : .off
            screenMenu.addItem(entry)
        }
        screens.submenu = screenMenu
        screens.isEnabled = settings.enabled && connected.count > 1
        menu.addItem(screens)
        menu.addItem(.separator())
        let hide = NSMenuItem(title: "Automatisch ausblenden", action: #selector(toggleAutoHide), keyEquivalent: "")
        hide.target = self
        hide.state = settings.autoHide ? .on : .off
        hide.isEnabled = settings.enabled
        menu.addItem(hide)
        item.submenu = menu
        return item
    }

    @objc private func toggleEnabled() { UkishimaDockSettings.shared.enabled.toggle() }
    @objc private func toggleAutoHide() { UkishimaDockSettings.shared.autoHide.toggle() }
    @objc private func chooseScreen(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? Int else { return }
        UkishimaDockSettings.shared.screenNumber = number == NSScreen.screens.first?.ukishimaNumber ? nil : number
    }
    @objc private func chooseEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let edge = UkishimaDockEdge(rawValue: raw) else { return }
        UkishimaDockSettings.shared.edge = edge
    }
}

extension NSScreen {
    /// The display's number, stable while it stays connected.
    var ukishimaNumber: Int {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
    }
}
