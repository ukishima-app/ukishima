// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Where a dock popup opens from; set by the dock for its widgets.
private struct DockEdgeKey: EnvironmentKey { static let defaultValue = UkishimaDockEdge.bottom }

extension EnvironmentValues {
    var dockEdge: UkishimaDockEdge {
        get { self[DockEdgeKey.self] }
        set { self[DockEdgeKey.self] = newValue }
    }
}

/// Whether a popup shows; its content fades and grows with it.
@MainActor
final class UkishimaDockPopupState: ObservableObject {
    @Published var shown = false
    var edge: UkishimaDockEdge = .bottom
}

/// A panel next to the dock for a widget's details: opens from the dock's
/// side, closes with a click elsewhere or Escape.
@MainActor
final class UkishimaDockPopup {
    static let shared = UkishimaDockPopup()

    private let state = UkishimaDockPopupState()
    private var panel: UkishimaDockFolderWindow?
    private var monitors: [Any] = []
    private(set) var openID: String?

    private static let gap: CGFloat = 10

    /// Opens the content, or closes it when the same popup is open.
    func toggle<Content: View>(_ id: String, edge: UkishimaDockEdge, @ViewBuilder content: () -> Content) {
        if openID == id, panel?.isVisible == true { close(); return }
        UkishimaDockWindowPreview.shared.close()
        UkishimaDockFolderPanel.shared.close()
        openID = id
        state.edge = edge
        state.shown = false
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: UkishimaDockPopupFrame(state: state, content: content()))
        panel.contentView = hosting
        panel.setFrame(frame(size: hosting.fittingSize, edge: edge), display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        DispatchQueue.main.async { self.state.shown = true }
        watchClicks()
    }

    func close() {
        guard state.shown else { return }
        state.shown = false
        openID = nil
        stopWatching()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, !self.state.shown else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func makePanel() -> UkishimaDockFolderWindow {
        let panel = UkishimaDockFolderWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                             backing: .buffered, defer: false)
        panel.closesPopup = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    private func frame(size: CGSize, edge: UkishimaDockEdge) -> NSRect {
        let point = NSEvent.mouseLocation
        let dock = NSApp.windows.first { $0 is UkishimaDockPanel && $0.isVisible && $0.frame.contains(point) }?.frame
            ?? NSRect(origin: point, size: .zero)
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? dock
        var origin: NSPoint
        switch edge {
        case .bottom: origin = NSPoint(x: point.x - size.width / 2, y: dock.maxY + Self.gap)
        case .left: origin = NSPoint(x: dock.maxX + Self.gap, y: point.y - size.height / 2)
        case .right: origin = NSPoint(x: dock.minX - Self.gap - size.width, y: point.y - size.height / 2)
        }
        origin.x = min(max(origin.x, area.minX + 8), area.maxX - size.width - 8)
        origin.y = min(max(origin.y, area.minY + 8), area.maxY - size.height - 8)
        return NSRect(origin: origin, size: size)
    }

    private func watchClicks() {
        stopWatching()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in
            MainActor.assumeIsolated { UkishimaDockPopup.shared.close() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated {
                let popup = UkishimaDockPopup.shared
                if event.window !== popup.panel, !(event.window is UkishimaDockPanel) { popup.close() }
            }
            return event
        }) { monitors.append(local) }
    }

    private func stopWatching() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }
}

/// The popup's card: dark like the dock, growing out of the dock's side.
private struct UkishimaDockPopupFrame<Content: View>: View {
    @ObservedObject var state: UkishimaDockPopupState
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black.opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
            .fixedSize()
            .environment(\.colorScheme, .dark)
            .scaleEffect(state.shown || reduceMotion ? 1 : 0.96, anchor: anchor)
            .opacity(state.shown ? 1 : 0)
            .animation(state.shown ? .timingCurve(0.23, 1, 0.32, 1, duration: 0.2) : .easeOut(duration: 0.15),
                       value: state.shown)
    }

    private var anchor: UnitPoint {
        switch state.edge {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }
}
