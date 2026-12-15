// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The preview's window: never takes focus.
final class UkishimaDockPreviewWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// What the preview shows: one app's windows.
@MainActor
final class UkishimaDockPreviewState: ObservableObject {
    @Published var app: UkishimaDockApp?
    @Published var windows: [SwitcherItem] = []
    @Published var shown = false
    var edge: UkishimaDockEdge = .bottom
}

/// When the pointer rests on a running app, its windows show above it as
/// previews; a click brings one forward, minimized ones included.
@MainActor
final class UkishimaDockWindowPreview {
    static let shared = UkishimaDockWindowPreview()

    private let state = UkishimaDockPreviewState()
    private var panel: NSPanel?
    private var pending: DispatchWorkItem?
    private var hiding: DispatchWorkItem?
    private var overPanel = false

    private static let openDelay: TimeInterval = 0.45
    private static let closeDelay: TimeInterval = 0.25
    private static let gap: CGFloat = 10

    /// The pointer entered or left an app's icon.
    func hover(_ app: UkishimaDockApp, inside: Bool, edge: UkishimaDockEdge) {
        if inside {
            hiding?.cancel()
            pending?.cancel()
            // Moving from one app to the next swaps at once while the preview shows.
            let delay = state.shown ? 0 : Self.openDelay
            let work = DispatchWorkItem { UkishimaDockWindowPreview.shared.open(app, edge: edge) }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            pending?.cancel()
            scheduleClose()
        }
    }

    /// The pointer entered or left the preview itself.
    fileprivate func hoverPanel(_ inside: Bool) {
        overPanel = inside
        if inside { hiding?.cancel() } else { scheduleClose() }
    }

    func close() {
        pending?.cancel()
        hiding?.cancel()
        guard state.shown else { return }
        state.shown = false
        UkishimaDockWindows.shared.endPreviews()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, !self.state.shown else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func scheduleClose() {
        hiding?.cancel()
        let work = DispatchWorkItem {
            let preview = UkishimaDockWindowPreview.shared
            if !preview.overPanel { preview.close() }
        }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.closeDelay, execute: work)
    }

    private func open(_ app: UkishimaDockApp, edge: UkishimaDockEdge) {
        guard let running = app.running, !running.isTerminated,
              UkishimaDockFolderPanel.shared.openFolderID == nil else { return }
        let windows = UkishimaDockWindows.shared.windows(of: running.processIdentifier)
        guard !windows.isEmpty else { close(); return }
        state.app = app
        state.windows = windows
        state.edge = edge
        UkishimaDockWindows.shared.capturePreviews(for: windows)

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: UkishimaDockPreviewView(state: state))
        panel.contentView = hosting
        panel.setFrame(frame(size: hosting.fittingSize, edge: edge), display: true)
        // The preview names its windows itself; the app's name above would sit on it.
        UkishimaDockTooltip.shared.hide()
        panel.orderFrontRegardless()
        if !state.shown { DispatchQueue.main.async { self.state.shown = true } }
    }

    private func makePanel() -> NSPanel {
        let panel = UkishimaDockPreviewWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// Next to the dock, centred on the pointer, kept on the display.
    private func frame(size: CGSize, edge: UkishimaDockEdge) -> NSRect {
        let point = NSEvent.mouseLocation
        let dock = NSApp.windows.first {
            $0 is UkishimaDockPanel && $0.isVisible && $0.frame.insetBy(dx: -2, dy: -2).contains(point)
        }?.frame ?? NSRect(origin: point, size: .zero)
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
}

/// The app's windows side by side, each with its title.
private struct UkishimaDockPreviewView: View {
    @ObservedObject var state: UkishimaDockPreviewState
    @ObservedObject private var windows = UkishimaDockWindows.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let thumb = CGSize(width: 220, height: 138)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(state.app?.name ?? "")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
            HStack(alignment: .top, spacing: 12) {
                ForEach(state.windows.prefix(6)) { item in card(item) }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .fixedSize()
        .environment(\.colorScheme, .dark)
        .scaleEffect(state.shown || reduceMotion ? 1 : 0.96, anchor: anchor)
        .opacity(state.shown ? 1 : 0)
        .animation(state.shown ? .timingCurve(0.23, 1, 0.32, 1, duration: 0.2) : .easeOut(duration: 0.15),
                   value: state.shown)
        .onHover { UkishimaDockWindowPreview.shared.hoverPanel($0) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Fenster von \(state.app?.name ?? "")")
    }

    private var anchor: UnitPoint {
        switch state.edge {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private func card(_ item: SwitcherItem) -> some View {
        Button {
            UkishimaDockWindowPreview.shared.close()
            UkishimaDockWindows.shared.show(item)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08))
                    if let id = item.windowID, let image = windows.thumbnails[id] {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(6)
                            .opacity(item.isMinimized ? 0.55 : 1)
                    } else if let app = state.app {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                            .resizable().frame(width: 56, height: 56)
                            .opacity(item.isMinimized ? 0.55 : 1)
                    }
                }
                .frame(width: Self.thumb.width, height: Self.thumb.height)
                HStack(spacing: 6) {
                    if item.isMinimized {
                        Image(systemName: "minus.circle.fill").foregroundStyle(Color.white.opacity(0.7))
                            .accessibilityHidden(true)
                    }
                    Text(item.displayTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(width: Self.thumb.width, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(UkishimaDockPreviewPressStyle())
        .help(item.isMinimized ? "\(item.displayTitle) (minimiert)" : item.displayTitle)
        .accessibilityLabel(item.isMinimized ? "\(item.displayTitle), minimiert" : item.displayTitle)
    }
}

private struct UkishimaDockPreviewPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
