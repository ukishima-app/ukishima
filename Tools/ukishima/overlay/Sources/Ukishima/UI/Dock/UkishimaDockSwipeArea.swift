// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Turns a two-finger swipe or the scroll wheel over the widget area into a
/// page step: 1 forward, -1 back. Sits behind the widgets and never takes a click.
struct UkishimaDockSwipeArea: NSViewRepresentable {
    /// The step, the widget area on screen and the dock's frame on screen.
    let onStep: (Int, NSRect, NSRect) -> Void

    func makeNSView(context: Context) -> UkishimaDockSwipeView {
        let view = UkishimaDockSwipeView()
        view.onStep = onStep
        return view
    }

    func updateNSView(_ nsView: UkishimaDockSwipeView, context: Context) {
        nsView.onStep = onStep
    }
}

final class UkishimaDockSwipeView: NSView {
    var onStep: ((Int, NSRect, NSRect) -> Void)?

    private func step(_ direction: Int) {
        guard let window else { return }
        onStep?(direction, window.convertToScreen(convert(bounds, to: nil)), window.frame)
    }

    /// One step per trackpad gesture, however long it runs.
    private var travelled: CGFloat = 0
    private var stepped = false
    /// Wheel clicks step at most this often.
    private var lastWheelStep = Date.distantPast

    private static let threshold: CGFloat = 30
    private static let wheelPause: TimeInterval = 0.25
    private static let views = NSHashTable<UkishimaDockSwipeView>.weakObjects()
    private static var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { Self.views.remove(self) } else { Self.views.add(self) }
        Self.installMonitor()
    }

    /// Scroll events reach the view under the pointer first, a web widget
    /// for example; the monitor sees them before that and claims the ones
    /// over a widget area.
    private static func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            MainActor.assumeIsolated {
                for view in UkishimaDockSwipeView.views.allObjects where view.window === event.window {
                    let point = view.convert(event.locationInWindow, from: nil)
                    if view.bounds.contains(point) {
                        view.handle(event)
                        return nil
                    }
                }
                return event
            }
        }
    }

    private func handle(_ event: NSEvent) {
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        let delta = abs(dx) > abs(dy) ? dx : dy
        // Content follows the fingers: moving left (negative) shows the next page.
        let step = delta < 0 ? 1 : -1

        if !event.momentumPhase.isEmpty { return }
        if event.phase.isEmpty {
            // A mouse wheel: every click counts, with a short pause between steps.
            guard delta != 0, Date().timeIntervalSince(lastWheelStep) > Self.wheelPause else { return }
            lastWheelStep = Date()
            self.step(step)
            return
        }
        if event.phase.contains(.began) {
            travelled = 0
            stepped = false
        }
        travelled += delta
        if !stepped, abs(travelled) > Self.threshold {
            stepped = true
            self.step(travelled < 0 ? 1 : -1)
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            travelled = 0
            stepped = false
        }
    }
}
