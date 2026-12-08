// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The page dots in a small capsule just outside the dock, above the
/// widgets, shown only while pages turn. Clicks pass through it.
@MainActor
final class UkishimaDockPagePill {
    static let shared = UkishimaDockPagePill()

    private var panel: NSPanel?
    private var hiding: DispatchWorkItem?

    private static let gap: CGFloat = 6
    private static let shownFor: TimeInterval = 1.2

    /// - Parameters:
    ///   - area: the widget area on screen, to centre the capsule on.
    ///   - dock: the dock's frame on screen, to sit just outside it.
    func flash(count: Int, current: Int, area: NSRect, dock: NSRect, edge: UkishimaDockEdge) {
        guard count > 1 else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: PagePill(count: count, current: current, vertical: edge.isVertical))
        panel.contentView = hosting
        let size = hosting.fittingSize
        let origin: NSPoint
        switch edge {
        case .bottom: origin = NSPoint(x: area.midX - size.width / 2, y: dock.maxY + Self.gap)
        case .left: origin = NSPoint(x: dock.maxX + Self.gap, y: area.midY - size.height / 2)
        case .right: origin = NSPoint(x: dock.minX - Self.gap - size.width, y: area.midY - size.height / 2)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        hiding?.cancel()
        let work = DispatchWorkItem { UkishimaDockPagePill.shared.fadeOut() }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shownFor, execute: work)
    }

    private func fadeOut() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                if panel.alphaValue == 0 { panel.orderOut(nil) }
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = UkishimaDockPreviewWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                              backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

private struct PagePill: View {
    let count: Int
    let current: Int
    let vertical: Bool

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            ForEach(0..<count, id: \.self) { index in
                Circle().fill(Color.white.opacity(index == current ? 0.95 : 0.35)).frame(width: 6, height: 6)
            }
        }
        .padding(7)
        .background(Capsule().fill(Color.black.opacity(0.85)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
        .fixedSize()
        .accessibilityHidden(true)
    }
}
