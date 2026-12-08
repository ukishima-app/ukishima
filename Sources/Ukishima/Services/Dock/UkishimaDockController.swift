// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum UkishimaDockEdge: String, CaseIterable, Identifiable, Codable {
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

enum UkishimaDockSize: String, CaseIterable, Identifiable, Codable {
    case xsmall, small, medium, large, xlarge, xxlarge
    var id: String { rawValue }
    var title: String {
        switch self {
        case .xsmall: return "Sehr klein"
        case .small: return "Klein"
        case .medium: return "Mittel"
        case .large: return "Groß"
        case .xlarge: return "Sehr groß"
        case .xxlarge: return "Riesig"
        }
    }
    /// Height of an app icon, and of every widget in a horizontal dock.
    var icon: CGFloat {
        switch self {
        case .xsmall: return 36
        case .small: return 44
        case .medium: return 56
        case .large: return 72
        case .xlarge: return 88
        case .xxlarge: return 104
        }
    }
    /// The range a drag on the dock's divider can reach.
    static let iconRange: ClosedRange<CGFloat> = 32...120
}

enum UkishimaDockWidth: String, CaseIterable, Identifiable {
    case narrow, normal, wide
    var id: String { rawValue }
    var title: String {
        switch self {
        case .narrow: return "Schmal"
        case .normal: return "Normal"
        case .wide: return "Breit"
        }
    }
}

/// A folder of apps in the dock.
struct UkishimaDockFolder: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var apps: [String]

    /// How the folder stands in the list of pinned items.
    var token: String { Self.prefix + id }
    static let prefix = "folder:"
}

/// What a display's dock holds.
enum UkishimaDockContent: String, CaseIterable, Codable {
    case mixed, apps, widgets
    var title: String {
        switch self {
        case .mixed: return "Apps und Widgets"
        case .apps: return "Nur Apps"
        case .widgets: return "Nur Widgets"
        }
    }
}

/// How the dock looks on one display.
struct UkishimaDockDisplay: Codable, Equatable {
    var shown: Bool
    var edge: UkishimaDockEdge
    var size: UkishimaDockSize
    /// A size dragged at the divider; nil while one of the fixed sizes applies.
    var iconSize: Double?
    var icon: CGFloat { iconSize.map { CGFloat($0) } ?? size.icon }
    /// Missing in looks saved before there was a choice: both.
    var contentChoice: UkishimaDockContent?
    var content: UkishimaDockContent {
        get { contentChoice ?? .mixed }
        set { contentChoice = newValue }
    }
    var showsApps: Bool { content != .widgets }
    var showsWidgets: Bool { content != .apps }
    /// Widget pages, each with its widgets in the order they show: clock,
    /// agenda, music, timer, or "web.<id>" for an installed web widget.
    var widgetPages: [[String]]

    var widgets: [String] { widgetPages.flatMap { $0 } }
    func page(of widget: String) -> Int? { widgetPages.firstIndex { $0.contains(widget) } }

    /// Empty pages go; at least one page stays.
    mutating func tidy() {
        let kept = widgetPages.filter { !$0.isEmpty }
        widgetPages = kept.isEmpty ? [[]] : kept
    }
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
    @Published var autoHide: Bool {
        didSet { Self.defaults.set(autoHide, forKey: "autoHide"); UkishimaDockController.shared.apply() }
    }
    /// Bundle IDs and folder tokens, in the order they show.
    @Published var pinned: [String] {
        didSet { Self.defaults.set(pinned, forKey: "pinned") }
    }
    @Published var folders: [UkishimaDockFolder] {
        didSet { Self.defaults.set(try? JSONEncoder().encode(folders), forKey: "folders") }
    }
    /// Every set of connected displays gets its own look per display: the
    /// office with three, the laptop alone, home with an ultrawide. Keyed by
    /// the setup, then by the display.
    @Published private(set) var setups: [String: [String: UkishimaDockDisplay]] {
        didSet { Self.defaults.set(try? JSONEncoder().encode(setups), forKey: "setups") }
    }
    /// The last look of each display, whatever the setup: a known display
    /// keeps it when it joins a new setup.
    private var lastLook: [String: UkishimaDockDisplay] {
        didSet { Self.defaults.set(try? JSONEncoder().encode(lastLook), forKey: "lastLook") }
    }
    /// Where a display without a look of its own starts: the settings from
    /// before there were setups.
    private let template: UkishimaDockDisplay
    private let legacyScreen: Int?
    /// The widget page each display shows now.
    @Published var widgetPage: [String: Int] = [:]
    @Published var widths: [String: String] {
        didSet { Self.defaults.set(widths, forKey: "widths") }
    }
    /// The widgets Ukishima brings, by category, in the order the gallery shows them.
    static let builtInWidgets: [(id: String, title: String, category: String)] = [
        ("clock", "Uhr", "Uhr"), ("flipclock", "Klappuhr", "Uhr"), ("analogclock", "Analoguhr", "Uhr"),
        ("agenda", "Nächster Termin", "Kalender"), ("month", "Woche und Termine", "Kalender"),
        ("year", "Jahresfortschritt", "Kalender"),
        ("music", "Musik", "Musik"),
        ("timer", "Fokus-Timer", "Fokus"),
        ("cpu", "CPU", "System"), ("cpu.chart", "CPU-Verlauf", "System"),
        ("ram", "Arbeitsspeicher", "System"), ("ram.chart", "Arbeitsspeicher-Verlauf", "System"),
        ("battery", "Akku", "System"), ("disk", "Speicherplatz", "System"), ("network", "Netzwerk", "System"),
    ]

    private init() {
        let d = Self.defaults
        enabled = d.bool(forKey: "enabled")
        autoHide = d.bool(forKey: "autoHide")
        pinned = d.stringArray(forKey: "pinned") ?? Self.defaultPinned
        folders = d.data(forKey: "folders").flatMap { try? JSONDecoder().decode([UkishimaDockFolder].self, from: $0) } ?? []
        widths = d.dictionary(forKey: "widths") as? [String: String] ?? [:]
        template = UkishimaDockDisplay(
            shown: true,
            edge: UkishimaDockEdge(rawValue: d.string(forKey: "edge") ?? "") ?? .bottom,
            size: UkishimaDockSize(rawValue: d.string(forKey: "size") ?? "") ?? .medium,
            widgetPages: d.array(forKey: "widgetPages") as? [[String]]
                ?? [d.stringArray(forKey: "widgets") ?? ["clock", "agenda", "music", "timer"]])
        legacyScreen = d.object(forKey: "screen") as? Int
        setups = d.data(forKey: "setups")
            .flatMap { try? JSONDecoder().decode([String: [String: UkishimaDockDisplay]].self, from: $0) } ?? [:]
        lastLook = d.data(forKey: "lastLook")
            .flatMap { try? JSONDecoder().decode([String: UkishimaDockDisplay].self, from: $0) } ?? [:]
    }

    // MARK: - Displays and setups

    /// A display's lasting name: its UUID, the same each time it connects.
    static func displayID(_ screen: NSScreen) -> String {
        let number = CGDirectDisplayID(screen.ukishimaNumber)
        if let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
           let text = CFUUIDCreateString(nil, uuid) as String? {
            return text
        }
        return "\(screen.localizedName)-\(Int(screen.frame.width))x\(Int(screen.frame.height))"
    }

    /// The displays connected now, as one key.
    var setupKey: String { NSScreen.screens.map(Self.displayID).sorted().joined(separator: ",") }

    /// How the dock looks on the display in the current setup.
    func display(_ id: String) -> UkishimaDockDisplay {
        if let look = setups[setupKey]?[id] { return look }
        let screens = NSScreen.screens
        let index = screens.firstIndex { Self.displayID($0) == id }
        if var look = lastLook[id] {
            // A known display in a new setup keeps its look; alone, it always shows the dock.
            if screens.count == 1 { look.shown = true }
            return look
        }
        var look = lastLook.values.first ?? template
        look.shown = {
            guard let index else { return false }
            guard let number = self.legacyScreen else { return index == 0 }
            if number == UkishimaDockController.allScreens { return true }
            return screens[index].ukishimaNumber == number
                || (index == 0 && !screens.contains { $0.ukishimaNumber == number })
        }()
        return look
    }

    func display(of screen: NSScreen) -> UkishimaDockDisplay { display(Self.displayID(screen)) }

    /// Changes the look on one display in this setup. A change to where the
    /// dock shows lays the docks out again; widget changes only redraw.
    func update(_ id: String, relayout: Bool = false, _ change: (inout UkishimaDockDisplay) -> Void) {
        var look = display(id)
        change(&look)
        setups[setupKey, default: [:]][id] = look
        lastLook[id] = look
        if relayout { UkishimaDockController.shared.apply() }
    }

    /// Stores the looks of a setup the first time it is seen.
    func rememberSetup() {
        let key = setupKey
        guard setups[key] == nil else { return }
        var looks: [String: UkishimaDockDisplay] = [:]
        for screen in NSScreen.screens {
            let id = Self.displayID(screen)
            looks[id] = display(id)
        }
        setups[key] = looks
    }

    /// The edge of every display that shows a dock now.
    var shownEdges: Set<UkishimaDockEdge> {
        Set(NSScreen.screens.map(display(of:)).filter(\.shown).map(\.edge))
    }

    func width(of widget: String) -> UkishimaDockWidth {
        UkishimaDockWidth(rawValue: widths[widget] ?? "") ?? .normal
    }

    func setWidth(_ width: UkishimaDockWidth, of widget: String) { widths[widget] = width.rawValue }

    /// Removes the widget from the display's dock, or adds it to the page that shows now.
    func toggleWidget(_ widget: String, on display: String) {
        let current = widgetPage[display] ?? 0
        update(display) { look in
            if let page = look.page(of: widget) {
                look.widgetPages[page].removeAll { $0 == widget }
                look.tidy()
            } else if look.widgetPages.isEmpty {
                look.widgetPages = [[widget]]
            } else {
                look.widgetPages[min(max(0, current), look.widgetPages.count - 1)].append(widget)
            }
        }
    }

    /// Moves the widget within its page.
    func move(_ widget: String, by offset: Int, on display: String) {
        update(display) { look in
            guard let page = look.page(of: widget), let index = look.widgetPages[page].firstIndex(of: widget) else { return }
            let target = min(max(0, index + offset), look.widgetPages[page].count - 1)
            if target != index { look.widgetPages[page].swapAt(index, target) }
        }
    }

    func isFirstOnPage(_ widget: String, on display: String) -> Bool {
        let look = self.display(display)
        return look.page(of: widget).map { look.widgetPages[$0].first == widget } ?? true
    }

    func isLastOnPage(_ widget: String, on display: String) -> Bool {
        let look = self.display(display)
        return look.page(of: widget).map { look.widgetPages[$0].last == widget } ?? true
    }

    /// Puts the widget on another page; the page after the last is a new one.
    func moveWidget(_ widget: String, toPage target: Int, on display: String) {
        var shown = target
        update(display) { look in
            guard let from = look.page(of: widget), from != target else { return }
            look.widgetPages[from].removeAll { $0 == widget }
            if target >= look.widgetPages.count { look.widgetPages.append([widget]) } else { look.widgetPages[target].append(widget) }
            shown = min(target, look.widgetPages.count - 1) - (look.widgetPages[from].isEmpty && from < target ? 1 : 0)
            look.tidy()
        }
        widgetPage[display] = max(0, min(shown, self.display(display).widgetPages.count - 1))
    }

    /// Whether the app is in the dock, on its own or in a folder.
    func contains(_ bundleID: String) -> Bool {
        pinned.contains(bundleID) || folders.contains { $0.apps.contains(bundleID) }
    }

    func togglePin(_ bundleID: String) {
        if contains(bundleID) { unpin(bundleID) } else { pinned.append(bundleID) }
    }

    /// Takes the app out of the dock, wherever it is.
    func unpin(_ bundleID: String) {
        pinned.removeAll { $0 == bundleID }
        for index in folders.indices { folders[index].apps.removeAll { $0 == bundleID } }
        dropEmptyFolders()
    }

    func folder(_ id: String) -> UkishimaDockFolder? { folders.first { $0.id == id } }

    /// Puts the app into a new folder, at the app's place in the dock.
    func newFolder(with bundleID: String) {
        let folder = UkishimaDockFolder(id: UUID().uuidString, name: "Ordner", apps: [bundleID])
        let index = pinned.firstIndex(of: bundleID) ?? pinned.count
        unpin(bundleID)
        folders.append(folder)
        pinned.insert(folder.token, at: min(index, pinned.count))
    }

    /// Moves apps into a folder, from wherever they were.
    func add(_ bundleIDs: [String], toFolder id: String) {
        guard folder(id) != nil else { return }
        for bundleID in bundleIDs {
            pinned.removeAll { $0 == bundleID }
            for index in folders.indices where folders[index].id != id {
                folders[index].apps.removeAll { $0 == bundleID }
            }
            if let index = folders.firstIndex(where: { $0.id == id }), !folders[index].apps.contains(bundleID) {
                folders[index].apps.append(bundleID)
            }
        }
        dropEmptyFolders()
    }

    /// Takes the app out of its folder and puts it right after the folder.
    func takeOut(_ bundleID: String, fromFolder id: String) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].apps.removeAll { $0 == bundleID }
        let place = pinned.firstIndex(of: folders[index].token).map { $0 + 1 } ?? pinned.count
        pinned.insert(bundleID, at: place)
        dropEmptyFolders()
    }

    func rename(folder id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = name
    }

    /// Puts the folder's apps back into the dock on their own.
    func dissolve(folder id: String) {
        guard let folder = folder(id) else { return }
        let place = pinned.firstIndex(of: folder.token) ?? pinned.count
        pinned.removeAll { $0 == folder.token }
        pinned.insert(contentsOf: folder.apps.filter { !pinned.contains($0) }, at: min(place, pinned.count))
        folders.removeAll { $0.id == id }
    }

    /// Removes the folder and its apps from the dock.
    func remove(folder id: String) {
        guard let folder = folder(id) else { return }
        pinned.removeAll { $0 == folder.token }
        folders.removeAll { $0.id == id }
    }

    private func dropEmptyFolders() {
        let empty = folders.filter(\.apps.isEmpty)
        guard !empty.isEmpty else { return }
        let tokens = Set(empty.map(\.token))
        pinned.removeAll { tokens.contains($0) }
        folders.removeAll { $0.apps.isEmpty }
    }

    /// Asks for a new folder name.
    func askToRename(folder id: String) {
        guard let folder = folder(id) else { return }
        let alert = NSAlert()
        alert.messageText = "Ordner umbenennen"
        alert.addButton(withTitle: "Umbenennen")
        alert.addButton(withTitle: "Abbrechen")
        let field = NSTextField(string: folder.name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        rename(folder: id, to: field.stringValue)
    }

    static func bundleID(ofAppAt url: URL) -> String? {
        guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier,
              id != Bundle.main.bundleIdentifier else { return nil }
        return id
    }

    func isPinned(appAt url: URL) -> Bool {
        Self.bundleID(ofAppAt: url).map(contains) ?? false
    }

    /// Keeps the apps in the dock; other files are ignored. Returns whether any was an app.
    @discardableResult
    func pin(appsAt urls: [URL]) -> Bool {
        let ids = urls.compactMap(Self.bundleID(ofAppAt:))
        for id in ids where !contains(id) { pinned.append(id) }
        return !ids.isEmpty
    }

    /// Lets the user pick apps from the Applications folder to keep in the dock.
    func chooseApps() {
        let panel = NSOpenPanel()
        panel.title = "Apps zum Dock hinzufügen"
        panel.prompt = "Hinzufügen"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        pin(appsAt: panel.urls)
    }
}

/// While the Ukishima dock shows, the system dock hides itself and waits
/// so long before it comes back that it stays out of the way; the previous
/// choices come back when the Ukishima dock is turned off.
enum UkishimaSystemDock {
    private static let domain = "com.apple.dock" as CFString
    private static let autohide = "autohide" as CFString
    private static let delay = "autohide-delay" as CFString
    private static let savedAutohide = "systemDockAutohideBefore"
    private static let savedDelay = "systemDockDelayBefore"
    /// No saved delay: the key was not set before.
    private static let noDelay = -1.0
    /// Seconds the pointer must rest at the edge before the system dock shows.
    private static let hiddenDelay = 1000.0
    /// Another change to the system dock's settings waits for its restart.
    nonisolated(unsafe) static var needsRestart = false

    /// The edge the system dock sits at: bottom, left or right.
    static var edge: UkishimaDockEdge {
        let value = CFPreferencesCopyAppValue("orientation" as CFString, domain) as? String
        return UkishimaDockEdge(rawValue: value ?? "bottom") ?? .bottom
    }

    static func hide() {
        let defaults = UkishimaDockSettings.defaults
        if defaults.object(forKey: savedAutohide) == nil {
            defaults.set((CFPreferencesCopyAppValue(autohide, domain) as? Bool) ?? false, forKey: savedAutohide)
        }
        if defaults.object(forKey: savedDelay) == nil {
            defaults.set((CFPreferencesCopyAppValue(delay, domain) as? NSNumber)?.doubleValue ?? noDelay,
                         forKey: savedDelay)
        }
        apply(autohide: true, delay: hiddenDelay)
    }

    static func restore() {
        let defaults = UkishimaDockSettings.defaults
        guard let before = defaults.object(forKey: savedAutohide) as? Bool else { return }
        let delayBefore = defaults.object(forKey: savedDelay) as? Double ?? noDelay
        defaults.removeObject(forKey: savedAutohide)
        defaults.removeObject(forKey: savedDelay)
        apply(autohide: before, delay: delayBefore == noDelay ? nil : delayBefore)
    }

    /// Writes both values and restarts the system dock once, only if something changed.
    private static func apply(autohide wanted: Bool, delay wantedDelay: Double?) {
        let currentAutohide = (CFPreferencesCopyAppValue(autohide, domain) as? Bool) ?? false
        let currentDelay = (CFPreferencesCopyAppValue(delay, domain) as? NSNumber)?.doubleValue
        guard currentAutohide != wanted || currentDelay != wantedDelay else { return }
        CFPreferencesSetAppValue(autohide, wanted as CFBoolean, domain)
        CFPreferencesSetAppValue(delay, wantedDelay.map { $0 as NSNumber }, domain)
        CFPreferencesAppSynchronize(domain)
        restart()
    }

    /// Restarts the system dock if a change still waits for it.
    static func restartIfPending() {
        if needsRestart { restart() }
    }

    private static func restart() {
        needsRestart = false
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

/// Shows the dock at the chosen edge: on one display, or on every display.
@MainActor
final class UkishimaDockController: NSObject {
    static let shared = UkishimaDockController()
    /// Stored as the screen choice when the dock shows on every display.
    static let allScreens = -1

    private final class Placement {
        let panel: UkishimaDockPanel
        var size = CGSize(width: 400, height: 76)
        var shown = true
        var lastNearEdge = Date.distantPast
        init(panel: UkishimaDockPanel) { self.panel = panel }
    }

    /// One dock per display number.
    private var placements: [Int: Placement] = [:]
    private var screenObserver: NSObjectProtocol?
    private var hideTimer: Timer?

    private static let margin: CGFloat = 8

    func start() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { UkishimaDockController.shared.apply() }
            }
        apply()
    }

    /// The displays that get a dock now, in this setup.
    private var screens: [NSScreen] {
        NSScreen.screens.filter { UkishimaDockSettings.shared.display(of: $0).shown }
    }

    private func edge(of number: Int) -> UkishimaDockEdge {
        screen(number).map { UkishimaDockSettings.shared.display(of: $0).edge } ?? .bottom
    }

    func apply() {
        let settings = UkishimaDockSettings.shared
        guard settings.enabled else {
            hideTimer?.invalidate(); hideTimer = nil
            placements.values.forEach { $0.panel.orderOut(nil) }
            placements = [:]
            UkishimaSystemDock.restore()
            UkishimaDockWindows.shared.setRunning(false)
            UkishimaDockWindowPreview.shared.close()
            UkishimaDockFolderPanel.shared.close()
            return
        }
        settings.rememberSetup()
        // The system dock only has to make way when a dock here sits at its edge.
        if settings.shownEdges.contains(UkishimaSystemDock.edge) { UkishimaSystemDock.hide() } else { UkishimaSystemDock.restore() }
        UkishimaDockWindows.shared.setRunning(true)
        let targets = screens
        let wanted = Set(targets.map(\.ukishimaNumber))
        for (number, placement) in placements where !wanted.contains(number) {
            placement.panel.orderOut(nil)
            placements[number] = nil
        }
        for screen in targets {
            let number = screen.ukishimaNumber
            let placement = placements[number] ?? Placement(panel: makePanel())
            placements[number] = placement
            placement.panel.contentView = NSHostingView(rootView: UkishimaDockView(
                display: UkishimaDockSettings.displayID(screen), edge: settings.display(of: screen).edge,
                maxLength: maxLength(on: screen)) { size in
                    UkishimaDockController.shared.resize(size, screen: number)
                })
            placement.shown = true
            place(number)
            placement.panel.alphaValue = 1
            placement.panel.orderFrontRegardless()
        }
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

    /// Room along the dock's edge, so the dock can fit itself to small displays.
    private func maxLength(on screen: NSScreen) -> CGFloat {
        let area = screen.frame
        let menuBar = area.maxY - screen.visibleFrame.maxY
        return UkishimaDockSettings.shared.display(of: screen).edge.isVertical
            ? area.height - menuBar - 2 * Self.margin
            : area.width - 2 * Self.margin
    }

    private func makePanel() -> UkishimaDockPanel {
        let panel = UkishimaDockPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 76),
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

    fileprivate func resize(_ size: CGSize, screen number: Int) {
        guard let placement = placements[number], size.width > 0, size.height > 0, size != placement.size else { return }
        placement.size = size
        place(number)
    }

    private func screen(_ number: Int) -> NSScreen? {
        NSScreen.screens.first { $0.ukishimaNumber == number }
    }

    private func frame(for number: Int, visible: Bool) -> NSRect? {
        guard let screen = screen(number), let placement = placements[number] else { return nil }
        let area = screen.frame
        let menuBar = area.maxY - screen.visibleFrame.maxY
        let size = placement.size
        let middle = area.minY + (area.height - menuBar) / 2
        switch edge(of: number) {
        case .bottom:
            let y = visible ? area.minY + Self.margin : area.minY - size.height - 2
            return NSRect(x: area.midX - size.width / 2, y: y, width: size.width, height: size.height)
        case .left:
            let x = visible ? area.minX + Self.margin : area.minX - size.width - 2
            return NSRect(x: x, y: middle - size.height / 2, width: size.width, height: size.height)
        case .right:
            let x = visible ? area.maxX - size.width - Self.margin : area.maxX + 2
            return NSRect(x: x, y: middle - size.height / 2, width: size.width, height: size.height)
        }
    }

    private func place(_ number: Int) {
        guard let placement = placements[number], let target = frame(for: number, visible: placement.shown) else { return }
        placement.panel.setFrame(target, display: true)
    }

    /// With automatic hiding, each dock comes back when the pointer reaches
    /// its edge of its display and leaves shortly after the pointer moves away.
    private func trackPointer() {
        let point = NSEvent.mouseLocation
        for (number, placement) in placements {
            guard let screen = screen(number) else { continue }
            let area = screen.frame
            let atEdge: Bool
            switch edge(of: number) {
            case .bottom: atEdge = point.y <= area.minY + 3 && area.minX...area.maxX ~= point.x
            case .left: atEdge = point.x <= area.minX + 3 && area.minY...area.maxY ~= point.y
            case .right: atEdge = point.x >= area.maxX - 3 && area.minY...area.maxY ~= point.y
            }
            let overDock = placement.shown && placement.panel.frame.insetBy(dx: -8, dy: -8).contains(point)
                || NSApp.windows.contains {
                    ($0 is UkishimaDockPreviewWindow || $0 is UkishimaDockFolderWindow)
                        && $0.isVisible && $0.frame.insetBy(dx: -12, dy: -12).contains(point)
                }
            if atEdge || overDock { placement.lastNearEdge = Date() }
            let wantsShown = Date().timeIntervalSince(placement.lastNearEdge) < 0.6
            guard wantsShown != placement.shown else { continue }
            placement.shown = wantsShown
            guard let target = frame(for: number, visible: wantsShown) else { continue }
            let panel = placement.panel
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                panel.setFrame(frame(for: number, visible: true) ?? target, display: true)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.15
                    panel.animator().alphaValue = wantsShown ? 1 : 0
                }
            } else {
                panel.alphaValue = 1
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = wantsShown ? 0.22 : 0.18
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
                    panel.animator().setFrame(target, display: true)
                }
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
        show.toolTip = "Liegt das System-Dock an derselben Kante, bleibt es ausgeblendet und kommt beim Ausschalten zurück."
        menu.addItem(show)
        menu.addItem(.separator())

        // One section per display; with a single display it sits right here.
        let screens = NSScreen.screens
        if screens.count == 1, let screen = screens.first {
            displayItems(for: screen, single: true).forEach(menu.addItem)
        } else {
            let header = NSMenuItem(title: "Bildschirme (\(screens.count))", action: nil, keyEquivalent: "")
            header.isEnabled = false
            header.toolTip = "Diese Einrichtung merkt sich ihre eigenen Einstellungen."
            menu.addItem(header)
            for (index, screen) in screens.enumerated() {
                let look = settings.display(of: screen)
                let title = index == 0 ? "\(screen.localizedName) (Hauptbildschirm)" : screen.localizedName
                let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                entry.state = look.shown ? .on : .off
                let sub = NSMenu()
                displayItems(for: screen, single: false).forEach(sub.addItem)
                entry.submenu = sub
                entry.isEnabled = settings.enabled
                menu.addItem(entry)
            }
        }
        menu.addItem(.separator())
        let switchItem = NSMenuItem(title: "Zum System-Dock wechseln", action: #selector(switchToSystemDock), keyEquivalent: "")
        switchItem.target = self
        switchItem.isEnabled = settings.enabled
        switchItem.toolTip = "Zurück geht es mit einem Klick auf das Ukishima-Symbol im System-Dock."
        menu.addItem(switchItem)
        let add = NSMenuItem(title: "App hinzufügen …", action: #selector(addApps), keyEquivalent: "")
        add.target = self
        add.isEnabled = settings.enabled
        menu.addItem(add)
        menu.addItem(.separator())
        let hide = NSMenuItem(title: "Automatisch ausblenden", action: #selector(toggleAutoHide), keyEquivalent: "")
        hide.target = self
        hide.state = settings.autoHide ? .on : .off
        hide.isEnabled = settings.enabled
        menu.addItem(hide)
        item.submenu = menu
        return item
    }

    /// Show here, edge, size and widgets for one display.
    private func displayItems(for screen: NSScreen, single: Bool) -> [NSMenuItem] {
        let settings = UkishimaDockSettings.shared
        let id = UkishimaDockSettings.displayID(screen)
        let look = settings.display(id)
        var items: [NSMenuItem] = []
        if !single {
            let here = NSMenuItem(title: "Dock hier anzeigen", action: #selector(toggleShown(_:)), keyEquivalent: "")
            here.target = self
            here.representedObject = id
            here.state = look.shown ? .on : .off
            items.append(here)
            items.append(.separator())
        }
        let active = settings.enabled && look.shown
        for edge in UkishimaDockEdge.allCases {
            let entry = NSMenuItem(title: edge.title, action: #selector(chooseEdge(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = [id, edge.rawValue]
            entry.state = look.edge == edge ? .on : .off
            entry.isEnabled = active
            items.append(entry)
        }
        items.append(.separator())
        let sizes = NSMenuItem(title: "Größe", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for size in UkishimaDockSize.allCases {
            let entry = NSMenuItem(title: size.title, action: #selector(chooseSize(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = [id, size.rawValue]
            entry.state = look.iconSize == nil && look.size == size ? .on : .off
            sizeMenu.addItem(entry)
        }
        sizeMenu.addItem(.separator())
        let hint = NSMenuItem(title: "Stufenlos: am Trennstrich im Dock ziehen", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        sizeMenu.addItem(hint)
        sizes.submenu = sizeMenu
        sizes.isEnabled = active
        items.append(sizes)
        let contents = NSMenuItem(title: "Inhalt", action: nil, keyEquivalent: "")
        let contentMenu = NSMenu()
        for content in UkishimaDockContent.allCases {
            let entry = NSMenuItem(title: content.title, action: #selector(chooseContent(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = [id, content.rawValue]
            entry.state = look.content == content ? .on : .off
            contentMenu.addItem(entry)
        }
        contents.submenu = contentMenu
        contents.isEnabled = active
        items.append(contents)
        let widgets = NSMenuItem(title: "Widgets", action: nil, keyEquivalent: "")
        let widgetMenu = NSMenu()
        let web = UkishimaWidgetStore.shared.widgets.map { ("web.\($0.id)", $0.manifest.name) }
        for (widget, title) in UkishimaDockSettings.builtInWidgets.map({ ($0.id, $0.title) }) + web {
            let entry = NSMenuItem(title: title, action: #selector(toggleWidget(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = [id, widget]
            entry.state = look.widgets.contains(widget) ? .on : .off
            widgetMenu.addItem(entry)
        }
        widgets.submenu = widgetMenu
        widgets.isEnabled = active && look.showsWidgets
        items.append(widgets)
        return items
    }

    @objc private func addApps() { UkishimaDockSettings.shared.chooseApps() }
    @objc private func toggleEnabled() {
        if !UkishimaDockSettings.shared.enabled, UkishimaDockSwitch.inSystemDock {
            UkishimaDockSwitch.toUkishimaDock()
        } else {
            UkishimaDockSettings.shared.enabled.toggle()
        }
    }
    @objc private func switchToSystemDock() { UkishimaDockSwitch.toSystemDock() }
    @objc private func toggleAutoHide() { UkishimaDockSettings.shared.autoHide.toggle() }
    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2,
              let size = UkishimaDockSize(rawValue: pair[1]) else { return }
        UkishimaDockSettings.shared.update(pair[0]) { $0.size = size; $0.iconSize = nil }
    }
    @objc private func toggleWidget(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        UkishimaDockSettings.shared.toggleWidget(pair[1], on: pair[0])
    }
    @objc private func chooseContent(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2,
              let content = UkishimaDockContent(rawValue: pair[1]) else { return }
        UkishimaDockSettings.shared.update(pair[0]) { $0.content = content }
    }
    @objc private func toggleShown(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        UkishimaDockSettings.shared.update(id, relayout: true) { $0.shown.toggle() }
    }
    @objc private func chooseEdge(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2,
              let edge = UkishimaDockEdge(rawValue: pair[1]) else { return }
        UkishimaDockSettings.shared.update(pair[0], relayout: true) { $0.edge = edge }
    }
}

extension NSScreen {
    /// The display's number, stable while it stays connected.
    var ukishimaNumber: Int {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
    }
}
