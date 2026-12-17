// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import os

/// One app in the dock: pinned, running, or both.
struct UkishimaDockApp: Identifiable, Equatable {
    let bundleID: String
    let url: URL
    let name: String
    var running: NSRunningApplication?
    var id: String { bundleID }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bundleID == rhs.bundleID && lhs.running?.processIdentifier == rhs.running?.processIdentifier
    }
}

/// One place in the dock: an app, or a folder of apps.
enum UkishimaDockEntry: Identifiable, Equatable {
    case app(UkishimaDockApp)
    case folder(UkishimaDockFolder, [UkishimaDockApp])

    var id: String {
        switch self {
        case .app(let app): return app.id
        case .folder(let folder, _): return folder.token
        }
    }

    var apps: [UkishimaDockApp] {
        switch self {
        case .app(let app): return [app]
        case .folder(_, let apps): return apps
        }
    }
}

/// Pinned apps and folders, and the apps that are running, kept up to date.
@MainActor
final class UkishimaDockApps: ObservableObject {
    static let shared = UkishimaDockApps()

    @Published private(set) var pinned: [UkishimaDockEntry] = []
    @Published private(set) var others: [UkishimaDockApp] = []
    private var observers: [NSObjectProtocol] = []
    private var settingsWatch: Any?

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { UkishimaDockApps.shared.reload() }
            })
        }
        let settings = UkishimaDockSettings.shared
        settingsWatch = settings.$pinned.map { _ in () }.merge(with: settings.$folders.map { _ in () }).sink { _ in
            DispatchQueue.main.async { UkishimaDockApps.shared.reload() }
        }
        reload()
    }

    func reload() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        func runningApp(_ id: String) -> NSRunningApplication? { running.first { $0.bundleIdentifier == id } }
        let settings = UkishimaDockSettings.shared
        func dockApp(_ id: String) -> UkishimaDockApp? {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return UkishimaDockApp(bundleID: id, url: url, name: Self.name(of: url), running: runningApp(id))
        }
        pinned = settings.pinned.compactMap { token in
            if token.hasPrefix(UkishimaDockFolder.prefix) {
                guard let folder = settings.folders.first(where: { $0.token == token }) else { return nil }
                return .folder(folder, folder.apps.compactMap(dockApp))
            }
            return dockApp(token).map(UkishimaDockEntry.app)
        }
        others = running.compactMap { app in
            guard let id = app.bundleIdentifier, !settings.contains(id), id != Bundle.main.bundleIdentifier,
                  let url = app.bundleURL else { return nil }
            return UkishimaDockApp(bundleID: id, url: url, name: app.localizedName ?? Self.name(of: url), running: app)
        }
    }

    static func name(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func open(_ app: UkishimaDockApp) {
        UkishimaDockWindows.shared.open(app)
    }

    func open(_ files: [URL], with app: UkishimaDockApp) {
        NSWorkspace.shared.open(files, withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct UkishimaDockView: View {
    /// The display this dock shows on, as `UkishimaDockSettings.displayID`.
    let display: String
    let edge: UkishimaDockEdge
    /// Room along the edge on this display.
    let maxLength: CGFloat
    let onSize: (CGSize) -> Void
    @ObservedObject private var apps = UkishimaDockApps.shared
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var editor = UkishimaDockEditor.shared
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @ObservedObject private var windows = UkishimaDockWindows.shared
    @ObservedObject private var driveDrag = DriveDrag.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Which way the last page change went: 1 forward, -1 back.
    @State private var pageDirection = 1
    /// The size while a divider is being dragged; saved when the drag ends.
    @State private var liveIcon: CGFloat?
    @State private var dragStart: (icon: CGFloat, pointer: NSPoint)?
    /// Width of the row of apps and widgets; the toolbar above takes the same.
    @State private var rowWidth: CGFloat = 0
    /// A drive is held over this dock: its items step aside for the eject zone.
    @State private var ejectTargeted = false

    private var vertical: Bool { edge.isVertical }

    var body: some View {
        // Pinned apps and folders first, then the other running apps, as in the system dock.
        let look = settings.display(display)
        // A dock set to widgets only has a key that swaps its widgets for the apps and back.
        let appsKey = look.content == .widgets
        let appsSwapped = appsKey && settings.appsAreOn(display)
        let showsApps = look.showsApps || appsSwapped
        let showsWidgets = look.showsWidgets && !appsSwapped
        let entries = showsApps ? apps.pinned + apps.others.map(UkishimaDockEntry.app) : []
        // The toolbar only sits at a dock at the bottom; its key in the dock shows and hides it, on each display apart.
        let toolbar = look.toolbarShown && edge == .bottom
        let widgetsOnly = !showsApps
        let toolbarOn = toolbar && settings.toolbarIsOn(display, widgetsOnly: widgetsOnly)
        let plan = DockPlan.make(vertical: vertical, maxLength: maxLength, icon: liveIcon ?? look.icon,
                                 apps: showsApps, toolbarKey: toolbar, appsKey: appsKey, ichibaKey: settings.ichibaKey,
                                 pinned: entries.count,
                                 minimized: showsApps ? windows.minimized.count : 0,
                                 pages: showsWidgets ? visiblePages : [],
                                 widths: settings.widths(on: display), aspects: webAspects)
        let icon = plan.icon
        let hidden = entries.dropFirst(plan.shownPinned).flatMap(\.apps)
        VStack(spacing: DockPlan.spacing) {
        // The toolbar, a strip of keys above the dock and as wide as it. A dock of
        // widgets only shows it in the widgets' place instead, see the pager.
        if toolbarOn && !widgetsOnly {
            UkishimaDockToolbar(icon: icon, width: rowWidth > 0 ? rowWidth : nil)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
        stack {
            ForEach(entries.prefix(plan.shownPinned)) { entry in
                switch entry {
                case .app(let app): UkishimaDockAppButton(app: app, edge: edge)
                case .folder(let folder, let contents): UkishimaDockFolderButton(folder: folder, apps: contents, edge: edge)
                }
            }
            if !plan.hasWidgets && editor.isEditing(display) {
                // Editing a dock without widgets: a place for the first one.
                if plan.apps { divider(icon) }
                UkishimaDockEmptyDropZone(display: display, vertical: vertical)
            }
            if plan.hasWidgets {
                if plan.apps { divider(icon) }
                if toolbarOn && widgetsOnly {
                    // Keys as tall as the widgets, in the room the current page takes.
                    UkishimaDockToolbar(icon: (icon - 8) / 0.42, width: max(icon * 4, currentSpan(plan)))
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    pager(plan)
                }
                if editor.isEditing(display) && editor.newPage {
                    // "Neue Seite" while editing: the place for the first widget of the next page.
                    UkishimaDockEmptyDropZone(display: display, vertical: vertical, newPage: true)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
            if widgetsOnly && (plan.toolbarKey || plan.appsKey || plan.ichibaKey) {
                if plan.hasWidgets { divider(icon) }
                if plan.ichibaKey { UkishimaDockIchibaKey().dockSlot(edge: edge) }
                if plan.toolbarKey { UkishimaDockToolbarToggle(display: display, widgetsOnly: true).dockSlot(edge: edge) }
                if plan.appsKey { UkishimaDockAppsToggle(display: display).dockSlot(edge: edge) }
            }
            if plan.apps {
                divider(icon)
                if plan.needsFolder {
                    UkishimaDockRunningFolder(hidden: hidden, others: []).dockSlot(edge: edge)
                }
                ForEach(windows.minimized.prefix(plan.shownMinimized)) { item in
                    UkishimaDockMinimizedTile(item: item).dockSlot(edge: edge)
                }
                if plan.appsKey { UkishimaDockAppsToggle(display: display).dockSlot(edge: edge) }
                if plan.toolbarKey { UkishimaDockToolbarToggle(display: display, widgetsOnly: false).dockSlot(edge: edge) }
                if plan.ichibaKey { UkishimaDockIchibaKey().dockSlot(edge: edge) }
                UkishimaDockLauncherButton().dockSlot(edge: edge)
                UkishimaDockDownloads().dockSlot(edge: edge)
                UkishimaDockTrash().dockSlot(edge: edge)
                UkishimaDockSwitchButton().dockSlot(edge: edge)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        // While a drive is dragged, the whole row takes it. Held over the dock,
        // the items fade out and the eject zone takes their place.
        .opacity(driveDrag.active && ejectTargeted ? 0 : 1)
        // While a drive is dragged, no app, folder or trash takes it: the dock does, see DockDropTarget.
        .allowsHitTesting(!driveDrag.active)
        .overlay {
            if driveDrag.active && ejectTargeted {
                UkishimaDockEjectZone(vertical: vertical)
            }
        }
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.22), value: ejectTargeted)
        .onChange(of: driveDrag.active) { _, active in if !active { ejectTargeted = false } }
        }
        // One gap everywhere: between items and around them. The bar's corners
        // follow the tiles' corners at that distance, so the curves stay parallel.
        .padding(DockPlan.spacing)
        .background { UkishimaDockBackground(look: look, radius: icon * 0.25 + DockPlan.spacing) }
        .overlay(alignment: bandAlignment) { resizeBand(icon) }
        // An app dropped anywhere else on the dock stays in it. A drive held over
        // the dock opens the eject zone, also when the watch on the drag missed it.
        .onDrop(of: [.fileURL], delegate: DockDropTarget(settings: settings, targeted: $ejectTargeted))
        .environment(\.dockIcon, icon)
        .environment(\.dockEdge, edge)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize($0) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ukishima-Dock")
    }

    /// Widget pages as they can show: the timer only while the timer is on,
    /// a web widget only while it is installed; pages left empty drop out.
    private var visiblePages: [[String]] {
        settings.display(display).widgetPages.map { page in
            page.filter { id in
                if id == "timer" { return NotchTimerSupport.isEnabled() }
                if id.hasPrefix("web.") { return store.widgets.contains { "web.\($0.id)" == UkishimaWidgetID.base(id) } }
                return true
            }
        }
        .filter { !$0.isEmpty }
    }

    /// Length of the widget page this display shows now.
    private func currentSpan(_ plan: DockPlan) -> CGFloat {
        guard !plan.pages.isEmpty else { return 0 }
        return plan.pageLength(plan.pages[min(max(0, settings.widgetPage[display] ?? 0), plan.pages.count - 1)])
    }

    /// One page of widgets at a time, as wide as the widest page; a swipe or
    /// the scroll wheel over it, or a click on a dot, turns the page.
    @ViewBuilder private func pager(_ plan: DockPlan) -> some View {
        let count = plan.pages.count
        let current = min(max(0, settings.widgetPage[display] ?? 0), count - 1)
        // Each page is as long as its own widgets; the dock grows and shrinks with it as pages turn.
        let span = plan.pageLength(plan.pages[current])
        let editing = editor.isEditing(display)
        let content = ZStack {
            stack {
                ForEach(plan.pages[current], id: \.self) { id in
                    widget(id, width: plan.width(of: id))
                        .contextMenu { widgetMenu(id) }
                        .overlay { if editing { UkishimaDockEditOverlay(id: id, display: display, vertical: vertical) } }
                        .modifier(UkishimaDockWiggle(active: editing))
                }
            }
            .id(current)
            .transition(pageTransition)
        }
        .frame(width: vertical ? nil : span, height: vertical ? span : nil)
        .clipped()
        // While editing, a widget dropped beside the others goes to the end of the page.
        .dropDestination(for: String.self) { items, _ in
            guard editing, let payload = items.first else { return false }
            UkishimaDockEditor.shared.dropAtEnd(payload, on: display)
            return true
        }
        .background(UkishimaDockSwipeArea { step, area, dock in
            turnPage(by: step, count: count)
            UkishimaDockPagePill.shared.flash(count: count, current: min(max(0, settings.widgetPage[display] ?? 0), count - 1),
                                              area: area, dock: dock, edge: edge)
        })
        content
        .accessibilityElement(children: .contain)
        .accessibilityLabel(count > 1 ? "Widgets, Seite \(current + 1) von \(count)" : "Widgets")
        .accessibilityAction(named: "Nächste Seite") { turnPage(by: 1, count: count) }
        .accessibilityAction(named: "Vorige Seite") { turnPage(by: -1, count: count) }
    }

    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let forward: Edge = vertical ? .bottom : .trailing
        let back: Edge = vertical ? .top : .leading
        return .asymmetric(insertion: .move(edge: pageDirection > 0 ? forward : back).combined(with: .opacity),
                           removal: .move(edge: pageDirection > 0 ? back : forward).combined(with: .opacity))
    }

    private func turnPage(by offset: Int, count: Int) {
        let current = min(max(0, settings.widgetPage[display] ?? 0), count - 1)
        let target = min(max(0, current + offset), count - 1)
        guard target != current else { return }
        pageDirection = target > current ? 1 : -1
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) { settings.widgetPage[display] = target }
    }

    /// Shape of each installed web widget, by its dock id.
    private var webAspects: [String: CGFloat] {
        Dictionary(store.widgets.filter { !$0.manifest.isBlueprint }.map { ("web.\($0.id)", $0.manifest.size.aspect) },
                   uniquingKeysWith: { a, _ in a })
    }

    private func widget(_ id: String, width: UkishimaDockWidth) -> some View {
        UkishimaDockWidgetView(id: id, vertical: vertical, width: width, webMenu: { webMenuItems(id) }, display: display)
    }

    @ViewBuilder private func widgetMenu(_ id: String) -> some View {
        Button("Widgets bearbeiten …") { UkishimaDockEditor.shared.begin(on: display) }
        Divider()
        if !vertical {
            Menu("Breite") {
                ForEach(UkishimaDockWidth.allCases) { width in
                    Button {
                        settings.setWidth(width, of: id, on: display)
                    } label: {
                        if settings.width(of: id, on: display) == width { Label(width.title, systemImage: "checkmark") } else { Text(width.title) }
                    }
                }
            }
        }
        let look = settings.display(display)
        Button(vertical ? "Nach oben" : "Nach links") { settings.move(id, by: -1, on: display) }
            .disabled(settings.isFirstOnPage(id, on: display))
        Button(vertical ? "Nach unten" : "Nach rechts") { settings.move(id, by: 1, on: display) }
            .disabled(settings.isLastOnPage(id, on: display))
        Menu("Seite") {
            ForEach(look.widgetPages.indices, id: \.self) { page in
                Button {
                    settings.moveWidget(id, toPage: page, on: display)
                } label: {
                    if look.page(of: id) == page { Label("Seite \(page + 1)", systemImage: "checkmark") }
                    else { Text("Seite \(page + 1)") }
                }
            }
            Divider()
            Button("Neue Seite") { settings.moveWidget(id, toPage: look.widgetPages.count, on: display) }
        }
        Divider()
        Button("Anpassen …") { UkishimaDockEditor.shared.customize(id, on: display) }
        Button("Aus dem Dock entfernen") { settings.toggleWidget(id, on: display) }
    }

    /// The same menu for a web widget, which shows an AppKit menu.
    private func webMenuItems(_ id: String) -> [NSMenuItem] {
        let settings = UkishimaDockSettings.shared
        let display = self.display
        let look = settings.display(display)
        var items: [NSMenuItem] = [
            UkishimaClosureMenuItem("Widgets bearbeiten …") { UkishimaDockEditor.shared.begin(on: display) },
            .separator(),
        ]
        if !vertical {
            let widths = NSMenuItem(title: "Breite", action: nil, keyEquivalent: "")
            let menu = NSMenu()
            for width in UkishimaDockWidth.allCases {
                menu.addItem(UkishimaClosureMenuItem(width.title, checked: settings.width(of: id, on: display) == width) {
                    UkishimaDockSettings.shared.setWidth(width, of: id, on: display)
                })
            }
            widths.submenu = menu
            items.append(widths)
        }
        items.append(UkishimaClosureMenuItem(vertical ? "Nach oben" : "Nach links",
                                             enabled: !settings.isFirstOnPage(id, on: display)) {
            UkishimaDockSettings.shared.move(id, by: -1, on: display)
        })
        items.append(UkishimaClosureMenuItem(vertical ? "Nach unten" : "Nach rechts",
                                             enabled: !settings.isLastOnPage(id, on: display)) {
            UkishimaDockSettings.shared.move(id, by: 1, on: display)
        })
        let pages = NSMenuItem(title: "Seite", action: nil, keyEquivalent: "")
        let pageMenu = NSMenu()
        for page in look.widgetPages.indices {
            pageMenu.addItem(UkishimaClosureMenuItem("Seite \(page + 1)", checked: look.page(of: id) == page) {
                UkishimaDockSettings.shared.moveWidget(id, toPage: page, on: display)
            })
        }
        pageMenu.addItem(.separator())
        pageMenu.addItem(UkishimaClosureMenuItem("Neue Seite") {
            let settings = UkishimaDockSettings.shared
            settings.moveWidget(id, toPage: settings.display(display).widgetPages.count, on: display)
        })
        pages.submenu = pageMenu
        items.append(pages)
        items.append(.separator())
        items.append(UkishimaClosureMenuItem("Anpassen …") { UkishimaDockEditor.shared.customize(id, on: display) })
        if let web = store.widgets.first(where: { "web.\($0.id)" == UkishimaWidgetID.base(id) }) {
            items.append(UkishimaClosureMenuItem("Im Ichiba zeigen") {
                IchibaWindowController.shared.show(tab: .installed, detail: web.appID ?? web.manifest.id)
            })
        }
        items.append(UkishimaClosureMenuItem("Aus dem Dock entfernen") {
            UkishimaDockSettings.shared.toggleWidget(id, on: display)
        })
        return items
    }

    @ViewBuilder private func stack<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if vertical {
            VStack(spacing: DockPlan.spacing) { content() }
        } else {
            HStack(alignment: .bottom, spacing: DockPlan.spacing) { content() }
        }
    }

    /// The line between groups; dragging it makes the whole dock taller or
    /// shorter, as in the system dock.
    private func divider(_ icon: CGFloat) -> some View {
        Rectangle().fill(DockMetrics.ink.opacity(0.22))
            .frame(width: vertical ? icon * 0.7 : 1, height: vertical ? 1 : icon * 0.75)
            .overlay {
                Color.clear
                    .frame(width: vertical ? icon * 0.9 : 14, height: vertical ? 14 : icon)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
                    }
                    .gesture(DragGesture(minimumDistance: 1).onChanged { _ in resize() }.onEnded { _ in endResize() })
            }
            // Centred across the dock, now that the running dots no longer take a strip of their own.
            .frame(width: vertical ? icon : nil, height: vertical ? nil : icon)
            .accessibilityHidden(true)
    }

    /// The dock's inner edge, facing the screen: dragging it anywhere resizes the dock.
    private var bandAlignment: Alignment {
        switch edge {
        case .bottom: return .top
        case .left: return .trailing
        case .right: return .leading
        }
    }

    private func resizeBand(_ icon: CGFloat) -> some View {
        let thickness = max(6, icon * 0.15)
        return Color.clear
            .frame(width: vertical ? thickness : nil, height: vertical ? nil : thickness)
            .frame(maxWidth: vertical ? nil : .infinity, maxHeight: vertical ? .infinity : nil)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1).onChanged { _ in resize() }.onEnded { _ in endResize() })
            .help("Ziehen ändert die Höhe des Docks")
            .accessibilityHidden(true)
    }

    /// Follows the pointer on the screen, not in the window, which grows with the dock.
    private func resize() {
        let pointer = NSEvent.mouseLocation
        let start = dragStart ?? (liveIcon ?? settings.display(display).icon, pointer)
        if dragStart == nil { dragStart = start }
        let delta: CGFloat
        switch edge {
        case .bottom: delta = pointer.y - start.pointer.y
        case .left: delta = pointer.x - start.pointer.x
        case .right: delta = start.pointer.x - pointer.x
        }
        let range = UkishimaDockSize.iconRange
        liveIcon = min(max(start.icon + delta * 0.6, range.lowerBound), range.upperBound).rounded()
    }

    private func endResize() {
        if let size = liveIcon {
            settings.update(display) { $0.iconSize = Double(size) }
        }
        liveIcon = nil
        dragStart = nil
    }
}

private struct DockIconKey: EnvironmentKey { static let defaultValue: CGFloat = 56 }

extension EnvironmentValues {
    /// Size of an app icon in the dock; widgets scale with it.
    var dockIcon: CGFloat {
        get { self[DockIconKey.self] }
        set { self[DockIconKey.self] = newValue }
    }
}

// MARK: - Slots

/// The running dot sits in the margin at the dock's outer edge, so apps and
/// widgets keep the same size and the same gap all around.
extension View {
    /// A click on a weather widget opens the detailed forecast in the browser.
    fileprivate func opensForecast() -> some View {
        contentShape(Rectangle())
            .onTapGesture {
                let weather = UkishimaWeather.shared
                // Without a report yet, a click loads again instead.
                if weather.report == nil { Task { await weather.load() } } else { weather.openForecast() }
            }
            .dockTooltip("Vorhersage im Browser öffnen")
    }
}

private struct DockSlot: ViewModifier {
    let edge: UkishimaDockEdge
    var running = false

    @ViewBuilder func body(content: Content) -> some View {
        let dot = Circle().fill(DockMetrics.ink.opacity(running ? 0.85 : 0)).frame(width: 4, height: 4)
            .accessibilityHidden(true)
        // Half the margin out, so the dot is centred between icon and edge.
        let out = DockPlan.spacing / 2 + 2
        switch edge {
        case .bottom: content.overlay(alignment: .bottom) { dot.offset(y: out) }
        case .left: content.overlay(alignment: .leading) { dot.offset(x: -out) }
        case .right: content.overlay(alignment: .trailing) { dot.offset(x: out) }
        }
    }
}

extension View {
    fileprivate func dockSlot(edge: UkishimaDockEdge, running: Bool = false) -> some View {
        modifier(DockSlot(edge: edge, running: running))
    }
}

enum DockMetrics {
    /// Solid, so widgets stay fully opaque however see-through the dock is.
    static let tile = Color(white: 0.08)

    /// The one inner margin of every widget, on every side.
    static func inset(_ icon: CGFloat) -> CGFloat { (icon * 0.14).rounded() }
    /// Text and marks follow the tile: white on dark tiles, near-black on light ones.
    static let ink = dynamic(dark: NSColor.white, light: NSColor(white: 0.08, alpha: 1))
    static let secondary = dynamic(dark: NSColor(white: 1, alpha: 0.7), light: NSColor(white: 0, alpha: 0.62))
    /// The opposite of ink, for a glyph on an ink-coloured disc.
    static let paper = dynamic(dark: NSColor.black, light: NSColor.white)

    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
    static let accentOnBlack = Color(red: 0.91, green: 0.341, blue: 0.29)
}

/// The desktop behind the dock, blurred like a menu's background.
/// The dock's bar. Plain, it is black at the chosen opacity. As glass the
/// desktop shows through blurred, lit from above: a sheen over the top half
/// and an edge that catches the light at the top and fades towards the bottom.
struct UkishimaDockBackground: View {
    let look: UkishimaDockDisplay
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if look.usesGlass {
            ZStack {
                UkishimaDockBlur(cornerRadius: radius)
                shape.fill(Color.black.opacity(look.opacity * 0.5))
                shape.fill(LinearGradient(stops: [
                    .init(color: DockMetrics.ink.opacity(0.16), location: 0),
                    .init(color: DockMetrics.ink.opacity(0.04), location: 0.45),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: [DockMetrics.ink.opacity(0.38), DockMetrics.ink.opacity(0.08)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        } else {
            shape.fill(Color.black.opacity(look.opacity))
                .overlay(shape.strokeBorder(DockMetrics.ink.opacity(0.1)))
        }
    }
}

struct UkishimaDockBlur: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.layer?.cornerRadius = cornerRadius
    }
}

/// Every pressable thing in the dock gets the same short press.
struct DockPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

// MARK: - Apps

private struct UkishimaDockAppButton: View {
    let app: UkishimaDockApp
    let edge: UkishimaDockEdge
    @ObservedObject private var badges = UkishimaDockBadges.shared
    @Environment(\.dockIcon) private var icon
    @State private var targeted = false

    var body: some View {
        Button { UkishimaDockApps.shared.open(app) } label: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable()
                .frame(width: icon, height: icon)
                .overlay(alignment: .topTrailing) {
                    if let label = badges.label(for: app.bundleID) { UkishimaDockBadge(label: label, icon: icon) }
                }
                .scaleEffect(targeted ? 1.08 : 1)
        }
        .buttonStyle(DockPressStyle())
        .dockTooltip(app.name)
        .accessibilityLabel(app.name)
        .accessibilityValue([app.running == nil ? nil : "läuft",
                             badges.label(for: app.bundleID).map { "Kennzeichen \($0)" }]
            .compactMap { $0 }.joined(separator: ", "))
        .dropDestination(for: URL.self) { urls, _ in
            UkishimaDockApps.shared.open(urls, with: app)
            return true
        } isTargeted: { targeted = $0 }
        .onHover { inside in UkishimaDockWindowPreview.shared.hover(app, inside: inside, edge: edge) }
        .contextMenu {
            let settings = UkishimaDockSettings.shared
            if settings.contains(app.bundleID) {
                Button("In neuen Ordner legen") { settings.newFolder(with: app.bundleID) }
                if !settings.folders.isEmpty {
                    Menu("In Ordner legen") {
                        ForEach(settings.folders) { folder in
                            Button(folder.name) { settings.add([app.bundleID], toFolder: folder.id) }
                        }
                    }
                }
                Divider()
                Button("Aus dem Dock entfernen") { settings.unpin(app.bundleID) }
            } else {
                Button("Im Dock behalten") { settings.togglePin(app.bundleID) }
            }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            if let running = app.running, !running.isHidden {
                Button("Ausblenden") { running.hide() }
            }
            if let running = app.running {
                Divider()
                Button("Beenden") { running.terminate() }
            }
        }
        .dockSlot(edge: edge, running: app.running != nil)
    }
}

/// The red badge an app puts on its icon, like "3" unread messages.
private struct UkishimaDockBadge: View {
    let label: String
    let icon: CGFloat

    var body: some View {
        let size = max(14, (icon * 0.36).rounded())
        let text = label.count > 4 ? String(label.prefix(3)) + "…" : label
        Text(text)
            .font(.system(size: size * 0.62, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, text.count > 1 ? size * 0.28 : 0)
            .frame(minWidth: size, minHeight: size)
            .background(Capsule().fill(Color(red: 1, green: 0.23, blue: 0.19)))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
            .offset(x: size * 0.22, y: -size * 0.18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// An app's icon at a small size, for menus.
private func dockMenuIcon(_ app: UkishimaDockApp) -> NSImage {
    let image = (NSWorkspace.shared.icon(forFile: app.url.path).copy() as? NSImage) ?? NSImage()
    image.size = NSSize(width: 16, height: 16)
    return image
}

/// A folder of apps: a click opens it as a grid, an app dropped on it joins it.
private struct UkishimaDockFolderButton: View {
    let folder: UkishimaDockFolder
    let apps: [UkishimaDockApp]
    let edge: UkishimaDockEdge
    @Environment(\.dockIcon) private var icon
    @State private var targeted = false

    var body: some View {
        Button {
            UkishimaDockFolderPanel.shared.toggle(folder, apps: apps, edge: edge)
        } label: {
            let mini = (icon - 20) / 2
            LazyVGrid(columns: [GridItem(.fixed(mini), spacing: 4), GridItem(.fixed(mini), spacing: 4)], spacing: 4) {
                ForEach(apps.prefix(4)) { app in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: mini, height: mini)
                }
            }
            .frame(width: icon, height: icon)
            .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous)
                .fill(DockMetrics.ink.opacity(targeted ? 0.2 : 0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(DockPressStyle())
        .dockTooltip(folder.name)
        .accessibilityLabel("Ordner \(folder.name), \(apps.count) Apps")
        .contextMenu {
            Button("Umbenennen …") { UkishimaDockSettings.shared.askToRename(folder: folder.id) }
            Button("Ordner auflösen") { UkishimaDockSettings.shared.dissolve(folder: folder.id) }
            Divider()
            Button("Ordner aus dem Dock entfernen") { UkishimaDockSettings.shared.remove(folder: folder.id) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let ids = urls.compactMap(UkishimaDockSettings.bundleID(ofAppAt:))
            UkishimaDockSettings.shared.add(ids, toFolder: folder.id)
            return !ids.isEmpty
        } isTargeted: { targeted = $0 }
        .dockSlot(edge: edge, running: apps.contains { $0.running != nil })
    }
}

/// A minimized window, shown as its preview with the app's icon in the corner.
private struct UkishimaDockMinimizedTile: View {
    let item: SwitcherItem
    @ObservedObject private var windows = UkishimaDockWindows.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        Button { UkishimaDockWindows.shared.show(item) } label: {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let id = item.windowID, let image = windows.thumbnails[id] {
                        Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: icon * 0.08, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: icon * 0.12, style: .continuous).fill(DockMetrics.tile)
                    }
                }
                .frame(width: icon * 0.9, height: icon * 0.9)
                .frame(width: icon, height: icon)
                if let app = NSRunningApplication(processIdentifier: item.pid), let url = app.bundleURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable().frame(width: icon * 0.42, height: icon * 0.42)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: icon, height: icon)
        }
        .buttonStyle(DockPressStyle())
        .dockTooltip("\(item.displayTitle) (minimiert)")
        .accessibilityLabel("\(item.displayTitle), minimiert, \(item.appName)")
        .contextMenu {
            Button("Wiederherstellen") { UkishimaDockWindows.shared.show(item) }
        }
    }
}

/// Apps without a place of their own: pinned apps that no longer fit on
/// this display, then the other running apps.
private struct UkishimaDockRunningFolder: View {
    let hidden: [UkishimaDockApp]
    let others: [UkishimaDockApp]
    @Environment(\.dockIcon) private var icon

    private var apps: [UkishimaDockApp] { hidden + others }

    var body: some View {
        Menu {
            ForEach(hidden) { app in
                Button { UkishimaDockApps.shared.open(app) } label: {
                    Label { Text(app.name) } icon: { Image(nsImage: dockMenuIcon(app)) }
                }
            }
            if !hidden.isEmpty && !others.isEmpty { Divider() }
            ForEach(others) { app in
                Button { UkishimaDockApps.shared.open(app) } label: {
                    Label { Text(app.name) } icon: { Image(nsImage: dockMenuIcon(app)) }
                }
            }
            if !others.isEmpty {
                Divider()
                Menu("Im Dock behalten") {
                    ForEach(others) { app in
                        Button(app.name) { UkishimaDockSettings.shared.togglePin(app.bundleID) }
                    }
                }
            }
            Divider()
            Button("App hinzufügen …") { UkishimaDockSettings.shared.chooseApps() }
        } label: {
            let mini = (icon - 20) / 2
            LazyVGrid(columns: [GridItem(.fixed(mini), spacing: 4), GridItem(.fixed(mini), spacing: 4)], spacing: 4) {
                ForEach(apps.prefix(4)) { app in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: mini, height: mini)
                }
            }
            .frame(width: icon, height: icon)
            .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(DockMetrics.tile))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .dockTooltip("Weitere Apps: \(apps.count)")
        .accessibilityLabel("Weitere Apps, \(apps.count)")
    }
}

/// Opens Ichiba; a right click lists the installed apps to open above the dock.
private struct UkishimaDockIchibaKey: View {
    @ObservedObject private var store = UkishimaWidgetStore.shared

    var body: some View {
        Button { IchibaWindowController.shared.show() } label: { SymbolTile(symbol: "storefront") }
            .buttonStyle(DockPressStyle())
            .dockTooltip("Ichiba 市場")
            .accessibilityLabel("Ichiba")
            .contextMenu {
                ForEach(store.apps) { app in
                    Button(app.manifest.name) {
                        UkishimaWebAppWindows.shared.toggleOverlay(app, from: UkishimaWebAppWindows.dockWindowUnderPointer())
                    }
                }
                if !store.apps.isEmpty { Divider() }
                Button("Apps im Ichiba …") { IchibaWindowController.shared.show(tab: .apps) }
                Button("Ichiba öffnen") { IchibaWindowController.shared.show() }
            }
    }
}

private struct UkishimaDockLauncherButton: View {
    var body: some View {
        Button { UkishimaLauncherController.shared.toggle() } label: { SymbolTile(symbol: "square.grid.3x3.fill") }
            .buttonStyle(DockPressStyle())
            .dockTooltip("Launcher  ⌥ Leertaste")
            .accessibilityLabel("Launcher")
    }
}

private struct UkishimaDockDownloads: View {
    var body: some View {
        Button {
            if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                NSWorkspace.shared.open(url)
            }
        } label: { SymbolTile(symbol: "arrow.down.circle") }
        .buttonStyle(DockPressStyle())
        .dockTooltip("Downloads")
        .accessibilityLabel("Downloads")
    }
}

/// Hands over to the system dock; Ukishima's icon there switches back.
private struct UkishimaDockSwitchButton: View {
    var body: some View {
        Button { UkishimaDockSwitch.toSystemDock() } label: { SymbolTile(symbol: "dock.arrow.down.rectangle") }
            .buttonStyle(DockPressStyle())
            .dockTooltip("Zum System-Dock wechseln")
            .accessibilityLabel("Zum System-Dock wechseln")
    }
}

/// In a dock set to widgets only: swaps the widgets for the apps and back, on this display.
private struct UkishimaDockAppsToggle: View {
    let display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = settings.appsAreOn(display)
        let title = on ? "Widgets zeigen" : "Apps zeigen"
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) {
                settings.toggleApps(display)
            }
        } label: {
            UkishimaDockModeTile(mode: on ? .widgets : .apps)
        }
        .buttonStyle(DockPressStyle())
        .dockTooltip(title)
        .accessibilityLabel(title)
    }
}

private struct UkishimaDockTrash: View {
    @State private var targeted = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash"))
        } label: { SymbolTile(symbol: "trash").scaleEffect(targeted ? 1.08 : 1) }
        .buttonStyle(DockPressStyle())
        .dockTooltip("Papierkorb")
        .accessibilityLabel("Papierkorb")
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls where url.isFileURL && !DriveDrag.isDrive(url) {
                try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
            return true
        } isTargeted: { targeted = $0 }
    }
}

/// Notices when a drive is being dragged anywhere, so the dock can open a
/// place to eject it. A drag writes the drag pasteboard once it starts; that
/// is checked while the mouse button is down, a few times a second.
@MainActor
final class DriveDrag: ObservableObject {
    static let shared = DriveDrag()
    nonisolated static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ukishima", category: "eject")
    @Published private(set) var active = false
    /// Counts entries into the dock, so a short exit does not close the eject zone.
    var entries = 0
    private var timer: Timer?
    private var pressed = false
    /// The drag pasteboard's count while no button is held. A drag that starts
    /// changes it; read at the press itself, a quick drag would already be in it.
    private var countWhileUp = NSPasteboard(name: .drag).changeCount

    private init() {
        let timer = Timer(timeInterval: 0.08, repeats: true) { _ in
            MainActor.assumeIsolated { DriveDrag.shared.tick() }
        }
        // Also while a menu or another drag keeps the run loop busy.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The top of a mounted drive, not the startup disk.
    nonisolated static func isDrive(_ url: URL) -> Bool {
        // The Finder may hand over a file reference (file:///.file/id=…); its path tells the volume.
        let url = (url as NSURL).filePathURL ?? url
        guard url.isFileURL, url.standardizedFileURL.path != "/" else { return false }
        if (try? url.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true { return true }
        // Drives under /Volumes, also when the resource value is not ready yet.
        let parts = url.standardizedFileURL.pathComponents
        return parts.count == 3 && parts[1] == "Volumes"
    }

    static func dragged() -> [URL] {
        (NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self],
                                               options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    private func tick() {
        let down = NSEvent.pressedMouseButtons & 1 == 1
        let board = NSPasteboard(name: .drag)
        pressed = down
        if !down {
            countWhileUp = board.changeCount
            // A moment longer, so the drop on the zone still lands.
            if active { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if !self.pressed { self.set(false) } } }
            return
        }
        guard !active, board.changeCount != countWhileUp else { return }
        let urls = Self.dragged()
        Self.log.debug("drag seen: \(urls.map(\.path).joined(separator: ", "), privacy: .public)")
        if !urls.isEmpty && urls.allSatisfy(Self.isDrive) { set(true) }
    }

    /// From a drop on the dock: the drag holds drives.
    func found() {
        Self.log.debug("drive over the dock")
        set(true)
    }

    /// The file URLs in a drop, read from its item providers.
    nonisolated static func urls(in providers: [NSItemProvider], _ done: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let box = URLBox()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                if let url = object as? URL { box.add(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { done(box.all) } }
    }

    /// Ejects off the main thread: it waits for the drive to let go.
    nonisolated static func eject(_ drives: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async {
            var failed = false
            for drive in drives {
                do {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: drive)
                    log.debug("ejected \(drive.path, privacy: .public)")
                } catch {
                    failed = true
                    log.error("eject failed for \(drive.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            // A drive still in use stays; the sound says so, as the Finder would.
            if failed { DispatchQueue.main.async { NSSound.beep() } }
        }
    }

    private func set(_ on: Bool) {
        guard on != active else { return }
        Self.log.debug("drive drag \(on ? "on" : "off", privacy: .public)")
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) { active = on }
    }
}

/// Lies over the dock's row while a drive is dragged. Held over it, the items
/// fade and this zone shows the eject symbol; dropping the drive ejects it.
private struct UkishimaDockEjectZone: View {
    let vertical: Bool
    private let targeted = true
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous)
        ZStack {
            if targeted {
                shape.fill(DockMetrics.tile)
                shape.strokeBorder(DockMetrics.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                if vertical {
                    Image(systemName: "eject.fill")
                        .font(.system(size: icon * 0.4, weight: .semibold))
                } else {
                    HStack(spacing: icon * 0.18) {
                        Image(systemName: "eject.fill")
                            .font(.system(size: icon * 0.4, weight: .semibold))
                        Text("Auswerfen")
                            .font(.system(size: max(12, icon * 0.24), weight: .semibold))
                    }
                }
            }
        }
        .foregroundStyle(DockMetrics.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(shape)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
        .accessibilityLabel("Laufwerk auswerfen")
        .allowsHitTesting(false)
    }
}

private struct SymbolTile: View {
    let symbol: String
    @Environment(\.dockIcon) private var icon

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: icon * 0.4, weight: .medium))
            .foregroundStyle(DockMetrics.ink)
            .frame(width: icon, height: icon)
            .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(DockMetrics.tile))
    }
}

// MARK: - Widgets

/// Widths at the medium size; other sizes scale them.
enum DockWidgetWidths {
    /// Variants share their base's sizes: "clock.matrix" is as wide as "clock".
    static func base(_ id: String) -> String {
        let id = UkishimaWidgetID.base(id)
        if id.hasPrefix("clock.") { return "clock" }
        if id.hasPrefix("analogclock.") { return "analogclock" }
        return id
    }

    static func value(_ kind: String, _ width: UkishimaDockWidth, icon: CGFloat) -> CGFloat {
        if let blueprint = UkishimaBlueprints.dockWidth(kind, width, icon: icon) { return blueprint }
        let kind = base(kind)
        if kind.hasPrefix("divider") { return max(9, (icon * 0.16).rounded()) }
        if kind.hasPrefix("spacer") { return (icon * 0.45).rounded() }
        let table: [String: [CGFloat]] = [
            "clock": [80, 150, 210], "agenda": [150, 270, 360],
            "music": [150, 290, 380], "timer": [110, 180, 240],
            "flipclock": [104, 120, 150], "analogclock": [56, 56, 56],
            "month": [150, 300, 380], "year": [150, 200, 260],
            "cpu": [56, 56, 56], "ram": [56, 56, 56], "battery": [56, 56, 56],
            "cpu.chart": [130, 170, 220], "ram.chart": [130, 170, 220],
            "disk": [110, 150, 200], "network": [110, 150, 210],
            "date": [56, 56, 56], "minimonth": [120, 200, 250], "upcoming": [160, 260, 340],
            "daybrowser": [160, 260, 340], "monthdots": [120, 160, 210], "events": [140, 240, 330],
            "weather": [96, 170, 250], "weather.forecast": [150, 260, 360], "weather.details": [150, 260, 330],
            "weather.sun": [140, 240, 300], "weather.horizon": [120, 170, 230],
            "weather.temp": [56, 56, 56], "weather.symbol": [56, 56, 56], "weather.wind": [56, 56, 56],
            "weather.humidity": [56, 56, 56],
            "music.vinyl": [70, 280, 360], "music.tape": [92, 300, 380], "music.cover": [56, 56, 56],
            "music.coverplayer": [180, 280, 360], "music.compact": [180, 260, 340],
        ]
        let row = table[kind] ?? [100, 160, 220]
        let index = UkishimaDockWidth.allCases.firstIndex(of: width) ?? 1
        // A tall dock stacks these widgets in two rows, so they need less width.
        let factor: CGFloat = stacks(kind, width, icon: icon) ? 0.62 : 1
        return (row[index] * icon / 56 * factor).rounded()
    }

    /// Widgets that switch to two rows once the dock is roomy.
    static func stacks(_ kind: String, _ width: UkishimaDockWidth, icon: CGFloat) -> Bool {
        width != .narrow && DockDensity(icon) >= .roomy
            && ["agenda", "month", "music", "timer", "network"].contains(kind)
    }

    /// Height in a vertical dock, as a multiple of the icon.
    static func verticalHeight(_ kind: String) -> CGFloat {
        if let blueprint = UkishimaBlueprints.dockHeight(kind) { return blueprint }
        let kind = base(kind)
        if kind.hasPrefix("divider") { return 0.16 }
        if kind.hasPrefix("spacer") { return 0.45 }
        switch kind {
        case "clock": return 1.15
        case "agenda", "month", "upcoming", "daybrowser", "events": return 1.45
        case "minimonth": return 1.6
        case "weather.forecast", "weather.details", "weather.sun": return 2.4
        case "weather.horizon": return 1.2
        case "flipclock": return 1.7
        default: return 1
        }
    }

    /// A web widget keeps its manifest's shape: as wide as its aspect.
    static func web(aspect: CGFloat, _ width: UkishimaDockWidth, icon: CGFloat) -> CGFloat {
        let factor: CGFloat = width == .narrow ? 0.8 : width == .wide ? 1.4 : 1
        return (icon * aspect * factor).rounded()
    }

    static func webVerticalHeight(aspect: CGFloat) -> CGFloat { 1 / max(0.5, aspect) }
}

/// One widget as the dock shows it, with its style from Ichiba. Ichiba uses
/// the same view for its previews.
struct UkishimaDockWidgetView: View {
    let id: String
    let vertical: Bool
    let width: UkishimaDockWidth
    var webMenu: @MainActor () -> [NSMenuItem] = { [] }
    /// The display it shows on, for a look of its own there; nil for the look on every display.
    var display: String? = nil
    /// Draws the widget in this style instead of its saved one, for previews of a choice.
    var styleOverride: UkishimaWidgetStyle? = nil
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @ObservedObject private var settings = UkishimaDockSettings.shared

    /// The saved style, with the look a variant stands for: in the gallery of
    /// their own, the look is part of what they are.
    private var style: UkishimaWidgetStyle {
        var style = styleOverride ?? settings.style(of: id, on: display)
        switch UkishimaWidgetID.kind(id) {
        case "clock.minimal": style.clockFace = "minimal"
        case "clock.matrix": style.clockFace = "matrix"
        case "clock.segment": style.clockFace = "segment"
        case "analogclock.modern": style.dialStyle = "modern"
        case "analogclock.classic": style.dialStyle = "classic"
        default: break
        }
        return style
    }

    var body: some View {
        let style = self.style
        DockEventAlert(on: UkishimaBuiltInWidgets.hasEventAlert(UkishimaWidgetID.base(id)) && (style.eventAlert ?? true),
                       blink: style.eventBlink ?? false) {
            DockLookResolver(style: style) { content }
        }
        .environment(\.dockWidgetLook, DockWidgetLook(style: style))
    }

    @ViewBuilder private var content: some View {
        let base = UkishimaWidgetID.base(id)
        if base.hasPrefix("web."), let installed = store.widgets.first(where: { "web.\($0.id)" == base }) {
            if installed.manifest.isBlueprint {
                UkishimaBlueprintWidget(widget: installed, dockID: id, vertical: vertical, width: width)
            } else {
                UkishimaDockWebWidget(widget: installed, vertical: vertical, width: width, menuItems: webMenu)
            }
        } else {
            UkishimaBuiltInWidgetContent(id: base, vertical: vertical, width: width)
        }
    }
}

/// The widgets Ukishima draws itself. Blueprints from Ichiba use them too:
/// a clock or the horizon draws with these, inside its blueprint.
struct UkishimaBuiltInWidgetContent: View {
    let id: String
    let vertical: Bool
    let width: UkishimaDockWidth

    var body: some View {
        switch id {
        case "clock", "clock.minimal", "clock.matrix", "clock.segment": UkishimaDockClock(vertical: vertical, width: width)
        case "agenda": UkishimaDockAgenda(vertical: vertical, width: width)
        case "music": UkishimaDockMusic(vertical: vertical, width: width)
        case "timer": UkishimaDockTimer(vertical: vertical, width: width)
        case "flipclock": UkishimaDockFlipClock(vertical: vertical, width: width)
        case "analogclock", "analogclock.modern", "analogclock.classic": UkishimaDockAnalogClock(vertical: vertical)
        case "month": UkishimaDockWeekAgenda(vertical: vertical, width: width)
        case "year": UkishimaDockYearProgress(vertical: vertical, width: width)
        case "date": UkishimaDockDate(vertical: vertical)
        case "minimonth": UkishimaDockMiniMonth(vertical: vertical, width: width)
        case "upcoming": UkishimaDockUpcoming(vertical: vertical, width: width)
        case "events": UkishimaDockEventList(vertical: vertical, width: width)
        case "daybrowser": UkishimaDockDayBrowser(vertical: vertical, width: width)
        case "monthdots": UkishimaDockMonthDots(vertical: vertical, width: width)
        case "weather": UkishimaDockWeather(vertical: vertical, width: width).opensForecast()
        case "weather.forecast": UkishimaDockWeatherForecast(vertical: vertical, width: width).opensForecast()
        case "weather.details": UkishimaDockWeatherDetails(vertical: vertical, width: width).opensForecast()
        case "weather.sun": UkishimaDockWeatherSun(vertical: vertical, width: width).opensForecast()
        case "weather.horizon": UkishimaDockWeatherHorizon(vertical: vertical, width: width).opensForecast()
        case _ where id.hasPrefix("divider"): UkishimaDockDivider(vertical: vertical)
        case _ where id.hasPrefix("spacer"): UkishimaDockSpacer(vertical: vertical)
        case "music.vinyl": UkishimaDockVinyl(vertical: vertical, width: width)
        case "music.tape": UkishimaDockTape(vertical: vertical, width: width)
        case "music.cover": UkishimaDockCoverOnly(vertical: vertical)
        case "music.coverplayer": UkishimaDockCoverPlayer(vertical: vertical, width: width)
        case "music.compact": UkishimaDockCompactPlayer(vertical: vertical, width: width)
        case "weather.temp", "weather.symbol", "weather.wind", "weather.humidity":
            UkishimaDockWeatherSquare(id: id, vertical: vertical).opensForecast()
        case "cpu", "ram", "battery": UkishimaDockRing(kind: id, vertical: vertical)
        case "cpu.chart", "ram.chart": UkishimaDockChart(kind: id, vertical: vertical, width: width)
        case "disk": UkishimaDockDisk(vertical: vertical, width: width)
        case "network": UkishimaDockNetwork(vertical: vertical, width: width)
        default:
            EmptyView()
        }
    }
}

/// What fits on this display. When the dock would run past the edge,
/// widgets get narrower first, then the icons smaller; after that widgets
/// leave from the end, and last of all pinned apps move into the folder.
private struct DockPlan {
    let vertical: Bool
    /// Apps, folders and the tools at the end; off for a widgets-only dock.
    let apps: Bool
    /// The key for the toolbar: next to the launcher, or after the widgets in a dock of widgets only.
    let toolbarKey: Bool
    /// The key that swaps a widgets-only dock's widgets for its apps and back.
    let appsKey: Bool
    var ichibaKey = false
    var icon: CGFloat
    var pages: [[String]]
    var widths: [String: UkishimaDockWidth]
    var shownPinned: Int
    let pinned: Int
    var shownMinimized: Int
    let aspects: [String: CGFloat]

    static let spacing: CGFloat = 8

    var needsFolder: Bool { shownPinned < pinned }

    func width(of id: String) -> UkishimaDockWidth { widths[id] ?? .normal }

    private func length(of id: String) -> CGFloat {
        if let aspect = aspects[UkishimaWidgetID.base(id)] {
            return vertical ? icon * DockWidgetWidths.webVerticalHeight(aspect: aspect)
                : DockWidgetWidths.web(aspect: aspect, width(of: id), icon: icon)
        }
        return vertical ? icon * DockWidgetWidths.verticalHeight(id)
            : DockWidgetWidths.value(id, width(of: id), icon: icon)
    }

    var hasWidgets: Bool { !pages.isEmpty }

    func pageLength(_ page: [String]) -> CGFloat {
        page.map(length(of:)).reduce(0, +) + Self.spacing * CGFloat(max(0, page.count - 1))
    }

    /// The longest page: what has to fit on the display, whichever page shows.
    var widgetSpan: CGFloat { pages.map(pageLength).max() ?? 0 }

    /// Length along the edge, the same sum the stack lays out.
    var length: CGFloat {
        var items = Array(repeating: icon, count: shownPinned)
        if hasWidgets {
            if apps { items.append(1) }
            items.append(widgetSpan)
        }
        if apps {
            items.append(1)
            if needsFolder { items.append(icon) }
            items += Array(repeating: icon, count: shownMinimized)
            items += Array(repeating: icon, count: 4 + (toolbarKey ? 1 : 0) + (appsKey ? 1 : 0) + (ichibaKey ? 1 : 0))
        } else if toolbarKey || appsKey || ichibaKey {
            if hasWidgets { items.append(1) }
            items += Array(repeating: icon, count: (toolbarKey ? 1 : 0) + (appsKey ? 1 : 0) + (ichibaKey ? 1 : 0))
        }
        return 2 * Self.spacing + items.reduce(0, +) + Self.spacing * CGFloat(max(0, items.count - 1))
    }

    static func make(vertical: Bool, maxLength: CGFloat, icon: CGFloat, apps: Bool, toolbarKey: Bool = false,
                     appsKey: Bool = false, ichibaKey: Bool = false, pinned: Int, minimized: Int,
                     pages: [[String]], widths saved: [String: String], aspects: [String: CGFloat]) -> DockPlan {
        var widths: [String: UkishimaDockWidth] = [:]
        for id in pages.flatMap({ $0 }) { widths[id] = UkishimaDockWidth(rawValue: saved[id] ?? "") ?? .normal }
        var plan = DockPlan(vertical: vertical, apps: apps, toolbarKey: toolbarKey, appsKey: appsKey, ichibaKey: ichibaKey, icon: icon, pages: pages, widths: widths,
                            shownPinned: pinned, pinned: pinned, shownMinimized: minimized, aspects: aspects)
        guard maxLength > 0, plan.length > maxLength else { return plan }
        if !vertical {
            for (from, to) in [(UkishimaDockWidth.wide, UkishimaDockWidth.normal), (.normal, .narrow)] {
                for id in plan.pages.flatMap({ $0 }).reversed() where plan.widths[id] == from {
                    plan.widths[id] = to
                    if plan.length <= maxLength { return plan }
                }
            }
        }
        for size in UkishimaDockSize.allCases.reversed() where size.icon < plan.icon {
            plan.icon = size.icon
            if plan.length <= maxLength { return plan }
        }
        // Then the longest page gives up its last widget, until it fits.
        while plan.hasWidgets {
            guard let longest = plan.pages.indices.max(by: { plan.pageLength(plan.pages[$0]) < plan.pageLength(plan.pages[$1]) })
            else { break }
            plan.pages[longest].removeLast()
            plan.pages.removeAll { $0.isEmpty }
            if plan.length <= maxLength { return plan }
        }
        // Minimized windows stay reachable through the app's preview.
        while plan.shownMinimized > 0 {
            plan.shownMinimized -= 1
            if plan.length <= maxLength { return plan }
        }
        while plan.shownPinned > 0 {
            plan.shownPinned -= 1
            if plan.length <= maxLength { return plan }
        }
        return plan
    }
}

/// A widget's tile: as tall as an icon in a horizontal dock, as wide as
/// an icon in a vertical one.
struct DockTile<Content: View>: View {
    let vertical: Bool
    let width: CGFloat
    /// Height in a vertical dock, as a multiple of the icon.
    var verticalHeight: CGFloat = 1
    /// The tile's colour; nil takes the widget's background from its style.
    var fill: Color? = nil
    @ViewBuilder let content: Content
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockAlertFill) private var alert

    var body: some View {
        let color = alert ?? fill ?? look.background
        // A light tile turns its text dark, so every colour keeps its contrast.
        let luminance = color.ukishimaLuminance
        let light = luminance > 0.18
        content
            .frame(width: vertical ? icon : width, height: vertical ? icon * verticalHeight : icon)
            .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(color))
            .clipShape(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous))
            .environment(\.colorScheme, light ? .light : .dark)
            .environment(\.dockWidgetLook, look.on(light: light, luminance: luminance))
    }
}

/// How much a widget shows, from the dock's height: more lines and details
/// as the dock grows, only the essentials when it is small.
enum DockDensity: Int, Comparable {
    case compact, regular, roomy, large

    init(_ icon: CGFloat) {
        switch icon {
        case ..<48: self = .compact
        case ..<70: self = .regular
        case ..<96: self = .roomy
        default: self = .large
        }
    }

    /// Lines of a list that fit the tile.
    var rows: Int {
        switch self {
        case .compact: return 1
        case .regular: return 2
        case .roomy: return 3
        case .large: return 4
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum DockFormat {
    static let hour: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH"; return f }()
    static let minute: DateFormatter = { let f = DateFormatter(); f.dateFormat = "mm"; return f }()
    static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    static let timeWithSeconds: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()
}

private struct UkishimaDockClock: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let seconds = look.style.seconds ?? false
        let face = look.style.clockFace ?? "standard"
        TimelineView(.periodic(from: .now, by: seconds ? 1 : 60)) { context in
            let now = context.date
            let time = (seconds ? DockFormat.timeWithSeconds : DockFormat.time).string(from: now)
            DockTile(vertical: vertical, width: DockWidgetWidths.value("clock", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("clock")) {
                if vertical {
                    VStack(spacing: 0) {
                        Text(DockFormat.hour.string(from: now))
                        Text(DockFormat.minute.string(from: now))
                    }
                    .font(.system(size: icon * 0.34, weight: .semibold))
                } else if face == "matrix" || face == "segment" {
                    // Sized to fit the tile: as tall as the dock allows, never wider than the tile.
                    let digits = CGFloat(time.filter(\.isNumber).count), colons = CGFloat(time.filter { $0 == ":" }.count)
                    let room = DockWidgetWidths.value("clock", width, icon: icon) - 2 * DockMetrics.inset(icon)
                    if face == "matrix" {
                        let perHeight = (digits * 6 + colons * 2 - 1) / 7
                        DockMatrixText(text: time, height: min(icon * 0.52, room / perHeight),
                                       color: look.readable(look.customAccent ?? Color(red: 0.35, green: 0.85, blue: 0.95)))
                    } else {
                        let perHeight = digits * 0.52 + colons * 0.22 + 0.1 * (digits + colons - 1)
                        DockSegmentText(text: time, height: min(icon * 0.5, room / perHeight),
                                        color: look.readable(look.customAccent ?? Color(red: 1, green: 0.3, blue: 0.38)))
                    }
                } else if face == "minimal" {
                    Text(time).font(.system(size: icon * (width == .narrow ? 0.34 : 0.44), weight: .light, design: .monospaced))
                } else if width == .wide || (width == .normal && DockDensity(icon) >= .roomy) {
                    VStack(spacing: 1) {
                        Text(now.formatted(width == .wide && DockDensity(icon) >= .roomy
                                           ? Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
                                           : Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .font(.system(size: max(11, icon * 0.18), weight: .medium))
                            .foregroundStyle(DockMetrics.secondary)
                        Text(time).font(.system(size: icon * 0.44, weight: .semibold))
                        if DockDensity(icon) == .large {
                            Text("KW \(Calendar.current.component(.weekOfYear, from: now))")
                                .font(.system(size: max(11, icon * 0.13), weight: .medium))
                                .foregroundStyle(DockMetrics.secondary)
                        }
                    }
                } else {
                    Text(time).font(.system(size: icon * (width == .narrow ? 0.36 : 0.5), weight: .semibold))
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(time) Uhr")
        }
    }
}

private struct UkishimaDockAgenda: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockWidgetLook) private var look
    @ObservedObject private var calendar = NotchCalendarService.shared
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockEdge) private var edge

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let today = NotchCalendarSupport.isEnabled()
                ? UkishimaDockAgendaList.groups(calendar.events, now: now)
                    .first { Calendar.current.isDate($0.day, inSameDayAs: now) }?.events ?? []
                : []
            // Timed events first; all-day ones when nothing else is left today.
            let timed = today.filter { !$0.allDay }
            let upcoming = timed.isEmpty ? today : timed
            let next = upcoming.first
            DockTile(vertical: vertical, width: DockWidgetWidths.value("agenda", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("agenda")) {
                if vertical {
                    VStack(spacing: 2) {
                        dateBlock(now)
                        if let next { small(Self.until(next.start, now: now)) }
                    }
                } else if DockWidgetWidths.stacks("agenda", width, icon: icon) {
                    // Two rows: the date and how many are left, then the next events.
                    // Under the date row there is room for two events at any roomy height.
                    let shown = Array(upcoming.prefix(min(2, DockDensity(icon).rows - 1)))
                    VStack(alignment: .leading, spacing: icon * 0.05) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(now.formatted(.dateTime.weekday(.abbreviated)).prefix(2).uppercased())
                                .font(.system(size: max(11, icon * 0.15), weight: .semibold))
                                .foregroundStyle(look.accent)
                            Text(now.formatted(.dateTime.day().month(.abbreviated)))
                                .font(.system(size: max(12, icon * 0.17), weight: .semibold))
                            Spacer(minLength: 4)
                            if today.count > shown.count {
                                small("+\(today.count - shown.count) heute")
                            }
                        }
                        if shown.isEmpty {
                            title("Keine Termine mehr")
                        } else {
                            ForEach(shown) { event in
                                HStack(spacing: 6) {
                                    Capsule().fill(look.readable(DockCalendar.color(event)))
                                        .frame(width: 2.5, height: icon * 0.16)
                                    title(event.title.isEmpty ? "Ohne Titel" : event.title)
                                    Spacer(minLength: 4)
                                    small(event.allDay ? "Ganztägig" : DockFormat.time.string(from: event.start))
                                }
                            }
                        }
                    }
                    .padding(DockMetrics.inset(icon))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: DockMetrics.inset(icon)) {
                        dateBlock(now).frame(width: icon * 0.55)
                        if width == .narrow {
                            small(next.map { Self.until($0.start, now: now) } ?? "frei")
                        } else {
                            let density = DockDensity(icon)
                            // Each event takes two lines from roomy on, one below.
                            let fit = width == .wide ? density.rows : max(1, density.rows - 1)
                            let shown = Array(upcoming.prefix(density >= .roomy ? max(1, fit - 1) : fit))
                            let more = today.count - shown.count
                            VStack(alignment: .leading, spacing: 2) {
                                if shown.isEmpty {
                                    title("Keine Termine mehr")
                                } else {
                                    ForEach(shown) { event in
                                        VStack(alignment: .leading, spacing: 0) {
                                            title(event.title.isEmpty ? "Ohne Titel" : event.title)
                                            if shown.count == 1 || DockDensity(icon) >= .roomy {
                                                small(event.allDay ? "Ganztägig"
                                                      : Self.until(event.start, now: now) + " · " + DockFormat.time.string(from: event.start))
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if more > 0 {
                                Text("+\(more)")
                                    .font(.system(size: max(11, icon * 0.2), weight: .semibold))
                                    .padding(.horizontal, 7)
                                    .frame(height: max(20, icon * 0.36))
                                    .background(Capsule().fill(DockMetrics.ink.opacity(0.14)))
                                    .accessibilityLabel("\(more) weitere heute")
                            }
                        }
                    }
                    .padding(.horizontal, DockMetrics.inset(icon))
                }
            }
            .lineLimit(1)
            .contentShape(Rectangle())
            .onTapGesture {
                UkishimaDockPopup.shared.toggle("agenda", edge: edge) { UkishimaDockAgendaList() }
            }
            .help("Alle Termine anzeigen")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Zeigt alle Termine der nächsten Tage")
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: max(12, icon * 0.22), weight: .semibold))
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: max(11, icon * 0.2), weight: .medium)).foregroundStyle(DockMetrics.secondary)
    }

    private func dateBlock(_ now: Date) -> some View {
        VStack(spacing: 0) {
            Text(now.formatted(.dateTime.weekday(.abbreviated)).prefix(2).uppercased())
                .font(.system(size: max(11, icon * 0.2), weight: .semibold))
                .foregroundStyle(look.accent)
            Text(now.formatted(.dateTime.day())).font(.system(size: icon * 0.4, weight: .semibold))
        }
    }

    private static func until(_ start: Date, now: Date) -> String {
        let minutes = Int(start.timeIntervalSince(now) / 60)
        if minutes <= 0 { return "läuft" }
        if minutes < 60 { return "in \(minutes) Min." }
        return "in \(minutes / 60) Std."
    }
}

private struct UkishimaDockMusic: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockWidgetLook) private var look
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let playback = music.playback
        let button = icon * 0.4
        DockTile(vertical: vertical, width: DockWidgetWidths.value("music", width, icon: icon),
                 fill: look.style.coverTint ?? true ? UkishimaCoverTint.color(for: music.artwork) : nil) {
            if vertical {
                ZStack { cover; playButton(playback, size: icon * 0.5) }
            } else if DockWidgetWidths.stacks("music", width, icon: icon) {
                // Two rows: cover, title and controls, then the progress with its times.
                VStack(alignment: .leading, spacing: icon * 0.06) {
                    HStack(spacing: icon * 0.1) {
                        cover.frame(width: icon * 0.4, height: icon * 0.4)
                            .clipShape(RoundedRectangle(cornerRadius: icon * 0.08, style: .continuous))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(playback?.track.title ?? "Gerade läuft nichts")
                                .font(.system(size: max(12, icon * 0.16), weight: .semibold))
                            if let artist = playback?.track.artist {
                                Text(artist).font(.system(size: max(11, icon * 0.14), weight: .medium))
                                    .foregroundStyle(DockMetrics.secondary)
                            }
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if DockDensity(icon) >= .large || width == .wide {
                            skipButton("backward.fill", .previous, label: "Zurück", size: icon * 0.28)
                        }
                        playButton(playback, size: icon * 0.32)
                        skipButton("forward.fill", .next, label: "Weiter", size: icon * 0.28)
                    }
                    if let playback, playback.duration > 0 { progress(playback) }
                }
                .padding(DockMetrics.inset(icon))
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: DockMetrics.inset(icon)) {
                    cover.frame(width: icon - 2 * DockMetrics.inset(icon), height: icon - 2 * DockMetrics.inset(icon))
                        .clipShape(RoundedRectangle(cornerRadius: icon * 0.14, style: .continuous))
                    if width != .narrow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(playback?.track.title ?? "Gerade läuft nichts")
                                .font(.system(size: max(12, icon * 0.22), weight: .semibold))
                            if let artist = playback?.track.artist, DockDensity(icon) >= .regular {
                                Text(artist).font(.system(size: max(11, icon * 0.19), weight: .medium))
                                    .foregroundStyle(DockMetrics.secondary)
                            }
                            if let playback, playback.duration > 0,
                               DockDensity(icon) >= .roomy || (width == .wide && DockDensity(icon) >= .regular) {
                                progress(playback)
                            }
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if width == .wide || DockDensity(icon) >= .large {
                        skipButton("backward.fill", .previous, label: "Zurück", size: button)
                    }
                    playButton(playback, size: button * 1.15)
                    if width != .narrow {
                        skipButton("forward.fill", .next, label: "Weiter", size: button)
                    }
                }
                .padding(.horizontal, DockMetrics.inset(icon))
            }
        }
        .help([playback?.track.title, playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }

    @ViewBuilder private var cover: some View {
        if let artwork = music.artwork {
            Image(nsImage: artwork).resizable().scaledToFill()
        } else {
            ZStack {
                DockMetrics.ink.opacity(0.12)
                Image(systemName: "music.note").font(.system(size: icon * 0.3, weight: .medium))
                    .foregroundStyle(DockMetrics.ink.opacity(0.7))
            }
        }
    }

    /// The bar with elapsed and total time under it.
    private func progress(_ playback: NotchPlayback) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let running = playback.isPlaying ? context.date.timeIntervalSince(playback.sampledAt) * playback.rate : 0
            let elapsed = min(playback.duration, max(0, playback.elapsed + running))
            let fraction = playback.duration > 0 ? elapsed / playback.duration : 0
            VStack(spacing: 2) {
                GeometryReader { proxy in
                    Capsule().fill(DockMetrics.ink.opacity(0.25))
                        .overlay(alignment: .leading) { Capsule().fill(DockMetrics.ink).frame(width: proxy.size.width * fraction) }
                }
                .frame(height: 3)
                if DockDensity(icon) >= .roomy {
                    HStack {
                        Text(Self.clock(elapsed))
                        Spacer()
                        Text(Self.clock(playback.duration))
                    }
                    .font(.system(size: max(10, icon * 0.15), weight: .medium).monospacedDigit())
                    .foregroundStyle(DockMetrics.secondary)
                }
            }
            .padding(.top, 3)
            .accessibilityHidden(true)
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func playButton(_ playback: NotchPlayback?, size: CGFloat) -> some View {
        Button { music.send(.toggle) } label: {
            Image(systemName: playback?.isPlaying == true ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(DockMetrics.paper)
                .frame(width: size, height: size)
                .background(Circle().fill(DockMetrics.ink))
        }
        .buttonStyle(DockPressStyle())
        .disabled(playback == nil)
        .opacity(playback == nil ? 0.4 : 1)
        .help(playback?.isPlaying == true ? "Pause" : "Abspielen")
        .accessibilityLabel(playback?.isPlaying == true ? "Pause" : "Abspielen")
    }

    private func skipButton(_ symbol: String, _ command: NotchPlaybackCommand, label: String, size: CGFloat) -> some View {
        Button { music.send(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(DockMetrics.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(DockMetrics.ink.opacity(0.16)))
        }
        .buttonStyle(DockPressStyle())
        .disabled(!music.canPerform(command))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A dark shade of the cover's main colour, so white text stays readable on it.
enum UkishimaCoverTint {
    nonisolated(unsafe) private static var cache: (image: ObjectIdentifier, color: Color)?

    static func color(for image: NSImage?) -> Color {
        guard let image else { return DockMetrics.tile }
        let key = ObjectIdentifier(image)
        if let cache, cache.image == key { return cache.color }
        var color = DockMetrics.tile
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            if let data = context.data?.assumingMemoryBound(to: UInt8.self) {
                // Keep the hue, darken to at most 35 % brightness: white text keeps 7:1 or more.
                let red = Double(data[0]) / 255, green = Double(data[1]) / 255, blue = Double(data[2]) / 255
                let brightest = max(red, green, blue, 0.001)
                let scale = min(1, 0.35 / brightest)
                color = Color(red: red * scale, green: green * scale, blue: blue * scale)
            }
        }
        cache = (key, color)
        return color
    }
}

private struct UkishimaDockTimer: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockWidgetLook) private var look
    @ObservedObject private var timer = NotchTimerService.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let session = timer.session
            let reading = session.reading(at: timer.now)
            let minutes = Int(reading) / 60
            let seconds = Int(reading) % 60
            let text = session.hasSession ? String(format: "%d:%02d", minutes, seconds) : "25:00"
            let color: Color = session.isRunning ? look.accent : DockMetrics.ink
            DockTile(vertical: vertical, width: DockWidgetWidths.value("timer", width, icon: icon)) {
                if !vertical && DockWidgetWidths.stacks("timer", width, icon: icon) {
                    // Two rows: what it is doing and the buttons, then the time.
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(session.hasSession ? (session.isRunning ? "Fokus" : "Pausiert") : "Bereit")
                                .font(.system(size: max(11, icon * 0.15), weight: .medium))
                                .foregroundStyle(DockMetrics.secondary)
                            Spacer(minLength: 4)
                            if session.hasSession {
                                round("stop.fill", label: "Timer beenden", size: icon * 0.3) { timer.cancel() }
                            }
                            round(session.isRunning ? "pause.fill" : "play.fill",
                                  label: session.isRunning ? "Anhalten" : "Starten", size: icon * 0.3, perform: action)
                        }
                        Spacer(minLength: 0)
                        Text(text).font(.system(size: icon * 0.34, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(color)
                    }
                    .padding(DockMetrics.inset(icon))
                } else if vertical || width == .narrow {
                    Button(action: action) {
                        Text(vertical ? (session.hasSession ? "\(max(1, Int(ceil(reading / 60))))" : "25") : text)
                            .font(.system(size: icon * (vertical ? 0.3 : 0.32), weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(color)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(DockPressStyle())
                } else {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.hasSession ? (session.isRunning ? "Fokus" : "Pausiert") : "Bereit")
                                .font(.system(size: max(11, icon * 0.18), weight: .medium))
                                .foregroundStyle(DockMetrics.secondary)
                            Text(text).font(.system(size: icon * 0.4, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(color)
                            if DockDensity(icon) >= .roomy && !session.hasSession {
                                Text("Klick startet 25 Minuten")
                                    .font(.system(size: max(10, icon * 0.13), weight: .medium))
                                    .foregroundStyle(DockMetrics.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        if width == .wide, session.hasSession {
                            round("stop.fill", label: "Timer beenden") { timer.cancel() }
                        }
                        round(session.isRunning ? "pause.fill" : "play.fill",
                              label: session.isRunning ? "Anhalten" : "Starten", perform: action)
                    }
                    .padding(.horizontal, DockMetrics.inset(icon))
                }
            }
            .help(session.hasSession ? "Fokus: \(text)" : "Fokus-Timer mit 25 Minuten starten")
            .accessibilityElement(children: .combine)
            .accessibilityLabel(session.hasSession ? "Fokus-Timer, \(text)" : "Fokus-Timer starten")
        }
    }

    private func round(_ symbol: String, label: String, size: CGFloat? = nil,
                       perform: @escaping () -> Void) -> some View {
        let size = size ?? icon - 2 * DockMetrics.inset(icon) - 8
        return Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(DockMetrics.ink.opacity(0.14)))
        }
        .buttonStyle(DockPressStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private func action() {
        if timer.session.completed { timer.cancel() }
        if timer.session.hasSession { timer.pauseOrResume() } else { timer.start(mode: .pomodoro, minutes: 25) }
    }
}

/// An installed web widget in the dock, at its manifest's shape.
private struct UkishimaDockWebWidget: View {
    let widget: UkishimaWidget
    let vertical: Bool
    let width: UkishimaDockWidth
    let menuItems: @MainActor () -> [NSMenuItem]
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let aspect = widget.manifest.size.aspect
        let tall = DockWidgetWidths.webVerticalHeight(aspect: aspect)
        let height = vertical ? icon * tall : icon
        // Web widgets are laid out for the notch, about 100 points tall;
        // the dock shows the same layout smaller instead of cutting it off.
        // An app's mini widget is its icon and fills the tile itself, without the dark tile behind it.
        DockTile(vertical: vertical, width: DockWidgetWidths.web(aspect: aspect, width, icon: icon),
                 verticalHeight: tall, fill: widget.appID != nil ? .clear : nil) {
            UkishimaWidgetWebView(widget: widget, zoom: height / 100, menuItems: menuItems)
                .id("\(widget.id)|\(widget.manifest.version ?? "")|\(store.settingsRevision)")
                .overlay {
                    // An app's mini widget opens its app on a click, whatever the page does.
                    if let appID = widget.appID {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard let app = store.apps.first(where: { $0.id == appID }) else { return }
                                UkishimaWebAppWindows.shared.toggleOverlay(app, from: UkishimaWebAppWindows.dockWindowUnderPointer())
                            }
                            .dockTooltip("\(widget.manifest.name) öffnen")
                    }
                }
        }
        .help(widget.manifest.name)
        .accessibilityLabel(widget.manifest.name)
    }
}

/// A thin line between widgets, to group them.
struct UkishimaDockDivider: View {
    let vertical: Bool
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let across = DockWidgetWidths.value("divider", .normal, icon: icon)
        Capsule().fill(Color.white.opacity(0.28))
            .frame(width: vertical ? icon * 0.6 : 1.5, height: vertical ? 1.5 : icon * 0.6)
            .frame(width: vertical ? icon : across, height: vertical ? across : icon)
            .accessibilityHidden(true)
    }
}

/// An empty gap between widgets.
struct UkishimaDockSpacer: View {
    let vertical: Bool
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let across = DockWidgetWidths.value("spacer", .normal, icon: icon)
        Color.clear
            .frame(width: vertical ? icon : across, height: vertical ? across : icon)
            .accessibilityHidden(true)
    }
}

/// Tells a widget how light its tile is before the tile is drawn, so the
/// colours it picks for itself, such as the accent, are checked against the
/// right background: its own, or the warning colour before an event.
private struct DockLookResolver<Content: View>: View {
    let style: UkishimaWidgetStyle
    @ViewBuilder let content: Content
    @Environment(\.dockAlertFill) private var alert

    var body: some View {
        let base = DockWidgetLook(style: style)
        let color = alert ?? base.background
        let luminance = color.ukishimaLuminance
        content.environment(\.dockWidgetLook, base.on(light: luminance > 0.18, luminance: luminance))
    }
}

/// Collects URLs from item providers that answer on other threads.
private final class URLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    func add(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
    var all: [URL] { lock.lock(); defer { lock.unlock() }; return urls }
}

/// The whole dock as a drop target: apps dropped on it are pinned, and a drive
/// held over it opens the eject zone, which then takes the drop.
private struct DockDropTarget: DropDelegate {
    let settings: UkishimaDockSettings
    let targeted: Binding<Bool>

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }

    func dropEntered(info: DropInfo) {
        let targeted = targeted
        DriveDrag.shared.entries += 1
        DriveDrag.urls(in: info.itemProviders(for: [.fileURL])) { urls in
            guard !urls.isEmpty, urls.allSatisfy(DriveDrag.isDrive) else { return }
            DriveDrag.shared.found()
            targeted.wrappedValue = true
        }
    }

    func dropExited(info: DropInfo) {
        let targeted = targeted
        let entry = DriveDrag.shared.entries
        // Showing the zone moves the dock's targets for a moment; only a real exit closes it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                guard DriveDrag.shared.entries == entry else { return }
                DriveDrag.log.debug("drag left the dock")
                targeted.wrappedValue = false
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }

    func performDrop(info: DropInfo) -> Bool {
        let settings = settings
        DriveDrag.log.debug("drop arrives at the dock")
        targeted.wrappedValue = false
        DriveDrag.urls(in: info.itemProviders(for: [.fileURL])) { urls in
            let drives = urls.filter(DriveDrag.isDrive)
            DriveDrag.log.debug("drop on the dock: \(urls.map(\.path).joined(separator: ", "), privacy: .public)")
            if !drives.isEmpty { DriveDrag.eject(drives) } else { _ = settings.pin(appsAt: urls) }
        }
        return true
    }
}
