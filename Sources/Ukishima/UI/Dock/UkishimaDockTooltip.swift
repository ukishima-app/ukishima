// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// A name in a small capsule just outside the dock, over the key the pointer
/// rests on, as the system dock shows an app's name. The dock is a panel that
/// never becomes key, so the system's own help tags rarely show there.
@MainActor
final class UkishimaDockTooltip {
    static let shared = UkishimaDockTooltip()

    private var panel: NSPanel?
    private var pending: DispatchWorkItem?
    private var current: String?

    private static let gap: CGFloat = 8
    private static let delay: TimeInterval = 0.35

    /// - Parameters:
    ///   - item: the key's frame on screen.
    ///   - dock: the dock window's frame on screen, to sit just outside it.
    func show(_ text: String, item: NSRect, dock: NSRect) {
        guard !text.isEmpty else { return }
        pending?.cancel()
        current = text
        // Moving from one key to the next shows the next name at once.
        if let panel, panel.isVisible, panel.alphaValue > 0 { place(text, item: item, dock: dock); return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.current == text else { return }
            self.place(text, item: item, dock: dock)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    func hide(_ text: String? = nil) {
        guard text == nil || text == current else { return }
        pending?.cancel()
        current = nil
        panel?.orderOut(nil)
    }

    private func place(_ text: String, item: NSRect, dock: NSRect) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: TooltipLabel(text: text))
        panel.contentView = hosting
        let size = hosting.fittingSize
        let screen = NSScreen.screens.first { $0.frame.intersects(dock) }?.frame ?? dock
        var origin: NSPoint
        // Which edge the dock sits on, from where its window is.
        if dock.minX - screen.minX < 40 && dock.height > dock.width {
            origin = NSPoint(x: dock.maxX + Self.gap, y: item.midY - size.height / 2)
        } else if screen.maxX - dock.maxX < 40 && dock.height > dock.width {
            origin = NSPoint(x: dock.minX - Self.gap - size.width, y: item.midY - size.height / 2)
        } else {
            origin = NSPoint(x: item.midX - size.width / 2, y: dock.maxY + Self.gap)
        }
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = UkishimaDockPreviewWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                              backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

private struct TooltipLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.black.opacity(0.85)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Finds where its view sits on screen, for the name above it.
private final class TooltipAnchor {
    weak var view: NSView?

    @MainActor var frames: (item: NSRect, dock: NSRect)? {
        guard let view, let window = view.window else { return nil }
        return (window.convertToScreen(view.convert(view.bounds, to: nil)), window.frame)
    }
}

private struct TooltipProbe: NSViewRepresentable {
    let anchor: TooltipAnchor

    func makeNSView(context: Context) -> NSView {
        let view = PassThroughView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }

    private final class PassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private struct DockTooltipModifier: ViewModifier {
    let text: String
    @State private var anchor = TooltipAnchor()

    func body(content: Content) -> some View {
        content
            .background(TooltipProbe(anchor: anchor))
            .onHover { inside in
                if inside, let frames = anchor.frames {
                    UkishimaDockTooltip.shared.show(text, item: frames.item, dock: frames.dock)
                } else {
                    UkishimaDockTooltip.shared.hide(text)
                }
            }
            .onDisappear { UkishimaDockTooltip.shared.hide(text) }
    }
}

extension View {
    /// The key's name just outside the dock while the pointer rests on it.
    func dockTooltip(_ text: String) -> some View {
        modifier(DockTooltipModifier(text: text))
    }
}
