// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Editing the widgets right in the dock, like a phone's home screen: the
/// widgets of one dock gently wiggle, each gets a minus to remove it and can
/// be dragged to another place, and a strip of every widget opens above the
/// dock to click or drag new ones in. Esc or "Fertig" ends it.
@MainActor
final class UkishimaDockEditor: ObservableObject {
    static let shared = UkishimaDockEditor()

    /// The display whose dock is being edited; nil while nothing is.
    @Published private(set) var display: String?
    /// "Neue Seite" was chosen: the next widget added or dropped starts a page of its own.
    @Published var newPage = false
    /// The widget whose look is being set, in place of the strip; nil shows the strip.
    @Published private(set) var customizing: String?

    private var panel: UkishimaDockLibraryPanel?

    private init() {}

    func isEditing(_ display: String) -> Bool { self.display == display }

    func begin(on display: String) {
        UkishimaDockSettings.shared.enabled = true
        self.display = display
        showLibrary(for: display)
    }

    func end() {
        display = nil
        newPage = false
        customizing = nil
        panel?.orderOut(nil)
        panel = nil
    }

    /// The dock under the pointer, or the main display's.
    func beginUnderPointer() {
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.screens.first
        guard let screen else { return }
        begin(on: UkishimaDockSettings.displayID(screen))
    }

    /// Sets a widget's look right at the dock: editing starts there if it has
    /// not, and the strip above the dock turns into the widget's options.
    func customize(_ widget: String, on display: String) {
        if self.display != display { begin(on: display) }
        customizing = widget
        if let panel { place(panel, for: display) }
    }

    /// Back from a widget's options to the strip of all widgets.
    func stopCustomizing() {
        customizing = nil
        if let panel, let display { place(panel, for: display) }
    }

    // MARK: Library above the dock

    private func showLibrary(for display: String) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: UkishimaDockLibrary(display: display))
        place(panel, for: display)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makePanel() -> UkishimaDockLibraryPanel {
        let panel = UkishimaDockLibraryPanel(contentRect: NSRect(x: 0, y: 0, width: 900, height: 250),
                                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Esc steps back from a widget's options first, then ends editing.
        panel.onCancel = {
            let editor = UkishimaDockEditor.shared
            if editor.customizing != nil { editor.stopCustomizing() } else { editor.end() }
        }
        return panel
    }

    /// Above a dock at the bottom, beside one at the left or right; never off the screen.
    private func place(_ panel: NSPanel, for display: String) {
        let screen = NSScreen.screens.first { UkishimaDockSettings.displayID($0) == display } ?? NSScreen.screens[0]
        let bounds = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        // The strip is wide and low; a widget's options are a narrower, taller card.
        let size = customizing == nil
            ? NSSize(width: min(1120, bounds.width), height: 250)
            : NSSize(width: min(600, bounds.width), height: min(580, bounds.height))
        let dock = UkishimaDockController.shared.dockFrame(of: display)
        let gap: CGFloat = 12
        var origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.minY)
        if let dock {
            switch UkishimaDockSettings.shared.display(display).edge {
            case .bottom: origin = NSPoint(x: dock.midX - size.width / 2, y: dock.maxY + gap)
            case .left: origin = NSPoint(x: dock.maxX + gap, y: dock.midY - size.height / 2)
            case .right: origin = NSPoint(x: dock.minX - gap - size.width, y: dock.midY - size.height / 2)
            }
        }
        origin.x = min(max(origin.x, bounds.minX), bounds.maxX - size.width)
        origin.y = min(max(origin.y, bounds.minY), bounds.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true, animate: panel.isVisible)
    }

    // MARK: Changes

    /// Adds a widget at the end of the page the dock shows now.
    func add(_ widget: String) {
        guard let display else { return }
        if newPage { return dropOnNewPage(UkishimaWidgetID.newPrefix + widget, on: display) }
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.25)) {
            UkishimaDockSettings.shared.add(widget, on: display)
        }
    }

    /// The first widget of a new page, after the last one; the dock turns to it.
    func dropOnNewPage(_ payload: String, on display: String) {
        let settings = UkishimaDockSettings.shared
        let pages = settings.display(display).widgetPages.filter { !$0.isEmpty }.count
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.25)) {
            settings.insert(payload, onPage: pages, at: 0, on: display)
        }
        newPage = false
    }

    func remove(_ widget: String, on display: String) {
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)) {
            UkishimaDockSettings.shared.update(display) { look in
                for page in look.widgetPages.indices { look.widgetPages[page].removeAll { $0 == widget } }
                look.tidy()
            }
        }
    }

    /// A widget dropped onto another one: before it or after it, by which half it landed on.
    func drop(_ payload: String, onto target: String, after: Bool, on display: String) {
        let settings = UkishimaDockSettings.shared
        let look = settings.display(display)
        guard payload != target, let page = look.page(of: target),
              let index = look.widgetPages[page].firstIndex(of: target) else { return }
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.25)) {
            settings.insert(payload, onPage: page, at: index + (after ? 1 : 0), on: display)
        }
    }

    /// A widget dropped on the dock but not on a widget: at the end of the page shown now.
    func dropAtEnd(_ payload: String, on display: String) {
        if newPage { return dropOnNewPage(payload, on: display) }
        let settings = UkishimaDockSettings.shared
        let look = settings.display(display)
        let page = min(max(0, settings.widgetPage[display] ?? 0), max(0, look.widgetPages.count - 1))
        let count = look.widgetPages.indices.contains(page) ? look.widgetPages[page].count : 0
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.25)) {
            settings.insert(payload, onPage: page, at: count, on: display)
        }
    }
}

/// The strip's window: it takes the keyboard for the search field and Esc.
final class UkishimaDockLibraryPanel: NSPanel {
    var onCancel: (@MainActor () -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

// MARK: - The strip of widgets

private struct UkishimaDockLibrary: View {
    let display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @ObservedObject private var editor = UkishimaDockEditor.shared
    @State private var category = ""
    @State private var query = ""
    @State private var added: String?

    private var entries: [UkishimaWidgetCatalog.Entry] {
        UkishimaWidgetCatalog.entries.filter { entry in
            (category.isEmpty || entry.category == category)
                && (query.isEmpty || entry.title.localizedCaseInsensitiveContains(query)
                    || entry.description.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        Group {
            if let id = editor.customizing {
                UkishimaDockCustomizer(id: id, display: display)
            } else {
                strip
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            chips
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(entries) { entry in
                        UkishimaDockLibraryCard(entry: entry, display: display, added: added == entry.id) {
                            UkishimaDockEditor.shared.add(entry.id)
                            added = entry.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { if added == entry.id { added = nil } }
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 118)
            Text(editor.newPage
                 ? "Klicke ein Widget an oder zieh eines ins Dock, auch eines, das schon drin ist: Es kommt auf die neue Seite."
                 : "Ein Klick fügt ein Widget an, durch Ziehen landet es an einer bestimmten Stelle. Im Dock öffnet ein Klick die Anpassung, Ziehen verschiebt das Widget und das Minus entfernt es.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Widgets bearbeiten").font(.headline)
            pageControl
            Spacer(minLength: 8)
            newPageButton
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Widget suchen", text: $query).textFieldStyle(.plain).frame(width: 130)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.08)))
            Button { IchibaWindowController.shared.show() } label: { Label("Mehr im Ichiba", systemImage: "storefront") }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: 160))
            Button { UkishimaDockEditor.shared.end() } label: { Text("Fertig") }
                .buttonStyle(IchibaPillStyle(kind: .primary, width: 160))
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Starts a page of its own: the next widget clicked or dropped goes there.
    /// A second click takes it back.
    private var newPageButton: some View {
        let on = editor.newPage
        return Button { editor.newPage.toggle() } label: {
            Label(on ? "Neue Seite …" : "Neue Seite", systemImage: on ? "checkmark.square" : "plus.square.on.square")
        }
        .buttonStyle(IchibaPillStyle(kind: on ? .accent : .neutral, width: 160))
        .help(on ? "Das nächste Widget, das du anklickst oder ins Dock ziehst, kommt auf eine neue Seite. Nochmal klicken bricht ab."
                 : "Eine weitere Seite im Dock anlegen")
    }

    /// Which page the widgets go on; the dock turns its page with it.
    @ViewBuilder private var pageControl: some View {
        let count = settings.display(display).widgetPages.filter { !$0.isEmpty }.count
        let current = min(max(0, settings.widgetPage[display] ?? 0), max(0, count - 1))
        if count > 1 {
            HStack(spacing: 4) {
                Button { settings.widgetPage[display] = max(0, current - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(current == 0)
                Text("Seite \(current + 1) von \(count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                Button { settings.widgetPage[display] = min(count - 1, current + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(current >= count - 1)
            }
            .buttonStyle(.borderless)
        }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("Alle", value: "")
                    ForEach(UkishimaWidgetCatalog.categories(), id: \.self) { chip($0, value: $0) }
                }
            }
            // The dock's own tools, not widgets: a line and a gap between widgets.
            Text("Werkzeuge").font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
            tool("divider", title: "Trenner", symbol: "line.diagonal")
            tool("spacer", title: "Abstand", symbol: "arrow.left.and.right")
        }
    }

    /// A click puts the tool at the end of the page, a drag at a place in the dock.
    private func tool(_ id: String, title: String, symbol: String) -> some View {
        Button { UkishimaDockEditor.shared.add(id) } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .draggable(UkishimaWidgetID.newPrefix + id) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.2)))
        }
        .help("\(title): klicken für das Ende der Seite, ziehen für eine Stelle im Dock")
    }

    private func chip(_ title: String, value: String) -> some View {
        let on = category == value
        return Button { category = value } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(on ? Color.white.opacity(0.9) : Color.white.opacity(0.08)))
                .foregroundStyle(on ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

/// One widget in the strip: its live preview and its name. A click adds it,
/// a drag takes a new copy into the dock.
private struct UkishimaDockLibraryCard: View {
    let entry: UkishimaWidgetCatalog.Entry
    let display: String
    let added: Bool
    let add: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: add) {
            VStack(spacing: 8) {
                UkishimaFittedWidget(id: entry.id, display: display, maxSize: CGSize(width: 176, height: 64))
                    .frame(width: 184, height: 72)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.35)))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: added ? "checkmark.circle.fill" : "plus.circle.fill")
                            .font(.system(size: 18))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.black, added ? Color.green : Color.white)
                            .padding(5)
                            .opacity(hovering || added ? 1 : 0)
                    }
                Text(entry.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .frame(width: 184)
            .scaleEffect(hovering ? 1.02 : 1)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(DockPressStyle())
        .onHover { hovering = $0 }
        .draggable(UkishimaWidgetID.newPrefix + entry.id) {
            UkishimaFittedWidget(id: entry.id, display: display, maxSize: CGSize(width: 176, height: 64))
        }
        .help(entry.description)
        .accessibilityLabel("\(entry.title) hinzufügen")
    }
}

/// A widget's look, set right above the dock in place of the strip.
private struct UkishimaDockCustomizer: View {
    let id: String
    let display: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button { UkishimaDockEditor.shared.stopCustomizing() } label: {
                    Label("Alle Widgets", systemImage: "chevron.left")
                }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: 160))
                Spacer()
                Button { UkishimaDockEditor.shared.end() } label: { Text("Fertig") }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: 160))
                    .keyboardShortcut(.defaultAction)
            }
            ScrollView {
                UkishimaWidgetEditor(id: id, display: display, inDock: true)
                    .id(id)
                    .padding(.bottom, 4)
            }
            .scrollIndicators(.automatic)
        }
    }
}

/// A widget as the dock draws it, shrunk to fit a box.
struct UkishimaFittedWidget: View {
    let id: String
    let display: String
    let maxSize: CGSize
    var icon: CGFloat = 48
    @State private var natural = CGSize.zero

    private var scale: CGFloat {
        guard natural.width > 0, natural.height > 0 else { return 1 }
        return min(1, maxSize.width / natural.width, maxSize.height / natural.height)
    }

    var body: some View {
        UkishimaDockWidgetView(id: id, vertical: false, width: .normal, display: display)
            .environment(\.dockIcon, icon)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
            .scaleEffect(scale)
            .frame(width: natural.width * scale, height: natural.height * scale)
            .allowsHitTesting(false)
    }
}

// MARK: - In the dock while editing

/// Laid over each widget of a dock being edited: it takes the clicks away from
/// the widget, shows the minus, lets the widget be dragged and takes drops.
struct UkishimaDockEditOverlay: View {
    let id: String
    let display: String
    let vertical: Bool
    @Environment(\.dockIcon) private var icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var editor = UkishimaDockEditor.shared
    @State private var targeted = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                let shape = RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous)
                let chosen = editor.customizing == id
                shape.fill(Color.white.opacity(targeted ? 0.18 : 0.001))
                    .overlay(shape.strokeBorder(Color.white.opacity(reduceMotion || targeted ? 0.5 : 0),
                                                style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                    .overlay(shape.strokeBorder(Color.white.opacity(chosen ? 0.9 : 0), lineWidth: 2))
                Button { UkishimaDockEditor.shared.remove(id, on: display) } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: max(16, icon * 0.3)))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.25))
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .padding(3)
                .help("Aus dem Dock entfernen")
                .accessibilityLabel("\(UkishimaWidgetCatalog.title(id)) entfernen")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !UkishimaDockSettings.isLayoutPiece(id) { editor.customize(id, on: display) }
            }
            .help(UkishimaDockSettings.isLayoutPiece(id) ? "" : "Anklicken zum Anpassen")
            .draggable(id) {
                UkishimaFittedWidget(id: id, display: display, maxSize: CGSize(width: 220, height: 80))
            }
            .dropDestination(for: String.self) { items, location in
                guard let payload = items.first else { return false }
                let after = vertical ? location.y > proxy.size.height / 2 : location.x > proxy.size.width / 2
                UkishimaDockEditor.shared.drop(payload, onto: id, after: after, on: display)
                return true
            } isTargeted: { targeted = $0 }
        }
    }
}

/// While editing, the widgets wiggle a little, as on a phone's home screen;
/// with reduced motion they stand still and show a dashed edge instead.
struct UkishimaDockWiggle: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each widget starts at its own point of the swing, so they do not move in step.
    @State private var phase = Double.random(in: 0...(2 * .pi))

    /// The angle comes straight from the clock, so the widgets stand still the
    /// moment editing ends; the timeline pauses then and draws nothing more.
    func body(content: Content) -> some View {
        let moving = active && !reduceMotion
        TimelineView(.animation(paused: !moving)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            content.rotationEffect(.degrees(moving ? sin(time * 2 * .pi * 3.2 + phase) * 1.1 : 0))
        }
    }
}

/// A dock being edited without any widget yet: a place to drop the first one.
struct UkishimaDockEmptyDropZone: View {
    let display: String
    let vertical: Bool
    /// The place for the first widget of a new page, after the page shown now.
    var newPage = false
    @Environment(\.dockIcon) private var icon
    @State private var targeted = false

    var body: some View {
        RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous)
            .strokeBorder(Color.white.opacity(targeted ? 0.8 : 0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(Color.white.opacity(targeted ? 0.12 : 0.04)))
            .overlay(Image(systemName: newPage ? "plus.square.on.square" : "plus").font(.system(size: icon * 0.3, weight: .semibold)).foregroundStyle(.secondary))
            .frame(width: vertical ? icon : icon * 3, height: vertical ? icon * 3 : icon)
            .dropDestination(for: String.self) { items, _ in
                guard let payload = items.first else { return false }
                UkishimaDockEditor.shared.dropAtEnd(payload, on: display)
                return true
            } isTargeted: { targeted = $0 }
            .accessibilityLabel("Widgets hierher ziehen")
    }
}
