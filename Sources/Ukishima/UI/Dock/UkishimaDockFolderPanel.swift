// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// A panel that can take key focus without bringing Ukishima to the front,
/// so Escape closes it.
final class UkishimaDockFolderWindow: NSPanel {
    /// Escape closes the widget popup instead of the folder.
    var closesPopup = false
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) {
        if closesPopup { UkishimaDockPopup.shared.close() } else { UkishimaDockFolderPanel.shared.close() }
    }
}

/// What the open folder shows; the panel reads it while it fades in and out.
@MainActor
final class UkishimaDockFolderState: ObservableObject {
    @Published var folder: UkishimaDockFolder?
    @Published var apps: [UkishimaDockApp] = []
    @Published var shown = false
    var edge: UkishimaDockEdge = .bottom
}

/// Opens a dock folder as a grid of its apps, next to the folder.
@MainActor
final class UkishimaDockFolderPanel {
    static let shared = UkishimaDockFolderPanel()

    private let state = UkishimaDockFolderState()
    private var panel: UkishimaDockFolderWindow?
    private var monitors: [Any] = []
    private var closing: DispatchWorkItem?

    private static let gap: CGFloat = 10

    var openFolderID: String? { panel?.isVisible == true ? state.folder?.id : nil }

    /// Opens the folder, or closes it when it is already open.
    func toggle(_ folder: UkishimaDockFolder, apps: [UkishimaDockApp], edge: UkishimaDockEdge) {
        if openFolderID == folder.id { close(); return }
        open(folder, apps: apps, edge: edge)
    }

    func open(_ folder: UkishimaDockFolder, apps: [UkishimaDockApp], edge: UkishimaDockEdge) {
        closing?.cancel()
        state.folder = folder
        state.apps = apps
        state.edge = edge
        state.shown = false

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: UkishimaDockFolderGrid(state: state))
        panel.contentView = hosting
        let size = hosting.fittingSize
        panel.setFrame(frame(size: size, edge: edge), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        DispatchQueue.main.async { self.state.shown = true }
        watchClicks()
    }

    func close() {
        guard let panel, panel.isVisible, state.shown || closing == nil else { return }
        state.shown = false
        stopWatching()
        let work = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
            self?.closing = nil
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    private func makePanel() -> UkishimaDockFolderWindow {
        let panel = UkishimaDockFolderWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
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

    /// Next to the dock, centred on the pointer that clicked the folder, kept on the display.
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

    /// A click anywhere outside the panel closes it.
    private func watchClicks() {
        stopWatching()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in
            MainActor.assumeIsolated { UkishimaDockFolderPanel.shared.close() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated {
                let panel = UkishimaDockFolderPanel.shared.panel
                if event.window !== panel, !(event.window is UkishimaDockPanel) {
                    UkishimaDockFolderPanel.shared.close()
                }
            }
            return event
        }) { monitors.append(local) }
    }

    private func stopWatching() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }
}

/// The open folder: its name and its apps as a grid.
private struct UkishimaDockFolderGrid: View {
    @ObservedObject var state: UkishimaDockFolderState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let columns = 4
    private static let icon: CGFloat = 64

    var body: some View {
        let count = min(Self.columns, max(1, state.apps.count))
        VStack(alignment: .leading, spacing: 14) {
            Text(state.folder?.name ?? "")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 8), count: count), spacing: 14) {
                ForEach(state.apps) { app in tile(app) }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .fixedSize()
        .environment(\.colorScheme, .dark)
        .scaleEffect(state.shown || reduceMotion ? 1 : 0.96, anchor: anchor)
        .opacity(state.shown ? 1 : 0)
        .animation(state.shown ? .timingCurve(0.23, 1, 0.32, 1, duration: 0.2) : .easeOut(duration: 0.15),
                   value: state.shown)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ordner \(state.folder?.name ?? "")")
    }

    /// The grid grows out of the side that faces the dock.
    private var anchor: UnitPoint {
        switch state.edge {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private func tile(_ app: UkishimaDockApp) -> some View {
        Button {
            UkishimaDockApps.shared.open(app)
            UkishimaDockFolderPanel.shared.close()
        } label: {
            VStack(spacing: 6) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                    .resizable()
                    .frame(width: Self.icon, height: Self.icon)
                Text(app.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: 92)
            }
            .frame(width: 92)
            .contentShape(Rectangle())
        }
        .buttonStyle(UkishimaDockFolderPressStyle())
        .help(app.name)
        .accessibilityLabel(app.name)
        .contextMenu {
            if let folder = state.folder {
                Button("Aus dem Ordner nehmen") {
                    UkishimaDockSettings.shared.takeOut(app.bundleID, fromFolder: folder.id)
                    state.apps.removeAll { $0.id == app.id }
                    if state.apps.isEmpty { UkishimaDockFolderPanel.shared.close() }
                }
            }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
        }
    }
}

private struct UkishimaDockFolderPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
