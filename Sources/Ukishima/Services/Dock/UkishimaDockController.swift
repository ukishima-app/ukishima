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
    /// How opaque the dock's black is, 0.3…1; nil is fully opaque.
    var backgroundOpacity: Double?
    /// The desktop shows through blurred, like a menu.
    var glass: Bool?
    var opacity: Double { backgroundOpacity ?? 1 }
    var usesGlass: Bool { glass ?? false }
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

    /// A row of keys above the dock, like a function row.
    var toolbar: Bool?
    var toolbarShown: Bool { toolbar ?? false }
    /// Widgets that look different on this display than everywhere else.
    var widgetStyles: [String: UkishimaWidgetStyle]?
    var widgetWidths: [String: String]?

    var widgets: [String] { widgetPages.flatMap { $0 } }
    func page(of widget: String) -> Int? { widgetPages.firstIndex { $0.contains(widget) } }

    /// Empty pages go; at least one page stays.
    mutating func tidy() {
        let kept = widgetPages.filter { !$0.isEmpty }
        widgetPages = kept.isEmpty ? [[]] : kept
    }
}

/// Widget ids in the dock: "clock", or a copy of it as "clock#3f9a2c".
enum UkishimaWidgetID {
    /// Marks a drag from the gallery or the tools: always a new widget, never a move.
    static let newPrefix = "new:"

    static func base(_ id: String) -> String {
        id.split(separator: "#", maxSplits: 1).first.map(String.init) ?? id
    }

    /// What a dock entry is for its looks and options: a blueprint counts as
    /// the built-in widget it replaces, everything else as itself.
    static func kind(_ id: String) -> String {
        UkishimaBlueprints.builtIn(for: id) ?? base(id)
    }
}

/// Dock preferences, kept apart from the app's own preferences.
@MainActor
final class UkishimaDockSettings: ObservableObject {
    static let shared = UkishimaDockSettings()
    nonisolated static let defaults = UserDefaults(suiteName: "de.jblab.ukishima.dock") ?? .standard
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
    private var template: UkishimaDockDisplay
    private let legacyScreen: Int?
    /// The widget page each display shows now.
    @Published var widgetPage: [String: Int] = [:]
    @Published var widths: [String: String] {
        didSet { Self.defaults.set(widths, forKey: "widths") }
    }
    /// Colours and options per widget, chosen in Ichiba; the same on every display.
    /// The keys of the toolbar above the dock, in their order; the same on every display.
    @Published var toolbarTools: [UkishimaDockTool] {
        didSet { Self.defaults.set(toolbarTools.map(\.rawValue), forKey: "toolbarTools") }
    }

    /// Before each display had its own: the toolbar folded away everywhere. Only read as the start for displays without a choice.
    private let toolbarHiddenBefore: Bool
    /// Per display: whether the toolbar shows. With apps in the dock it sits above them and its key folds it away;
    /// in a dock of widgets only, its key swaps the widgets for the toolbar and back.
    @Published private(set) var toolbarOn: [String: Bool] {
        didSet { Self.defaults.set(toolbarOn, forKey: "toolbarOn") }
    }

    /// A display without a choice yet shows the toolbar above its apps, and its widgets in a dock of widgets only.
    func toolbarIsOn(_ display: String, widgetsOnly: Bool) -> Bool {
        toolbarOn[display] ?? (widgetsOnly ? false : !toolbarHiddenBefore)
    }

    func toggleToolbar(_ display: String, widgetsOnly: Bool) {
        toolbarOn[display] = !toolbarIsOn(display, widgetsOnly: widgetsOnly)
    }

    /// Per display set to widgets only: whether its key shows the apps instead for now.
    @Published private(set) var appsOn: [String: Bool] {
        didSet { Self.defaults.set(appsOn, forKey: "appsOn") }
    }

    func appsAreOn(_ display: String) -> Bool { appsOn[display] ?? false }

    func toggleApps(_ display: String) { appsOn[display] = !appsAreOn(display) }
    /// A key in every dock that opens Ichiba; a right click lists the installed apps.
    @Published var ichibaKey: Bool {
        didSet { Self.defaults.set(ichibaKey, forKey: "ichibaKey") }
    }

    /// Numbers on app icons, such as unread messages, as in the macOS dock.
    @Published var appBadges: Bool {
        didSet {
            Self.defaults.set(appBadges, forKey: "appBadges")
            UkishimaDockBadges.shared.update(enabled: appBadges)
        }
    }

    /// Keys for the app in front on the left of the toolbar, as on a touch strip.
    @Published var toolbarAppKeys: Bool {
        didSet { Self.defaults.set(toolbarAppKeys, forKey: "toolbarAppKeys") }
    }

    func toggleTool(_ tool: UkishimaDockTool) {
        if toolbarTools.contains(tool) {
            toolbarTools.removeAll { $0 == tool }
        } else {
            // Kept in the order of the full list, so keys land where one expects them.
            toolbarTools = UkishimaDockTool.allCases.filter { toolbarTools.contains($0) || $0 == tool }
        }
    }

    @Published private(set) var widgetStyles: [String: UkishimaWidgetStyle] {
        didSet { Self.defaults.set(try? JSONEncoder().encode(widgetStyles), forKey: "widgetStyles") }
    }

    func style(of widget: String) -> UkishimaWidgetStyle { widgetStyles[widget] ?? UkishimaWidgetStyle() }

    func setStyle(of widget: String, _ change: (inout UkishimaWidgetStyle) -> Void) {
        var style = style(of: widget)
        change(&style)
        widgetStyles[widget] = style
    }
    // MARK: Per display

    /// A widget's look on one display: its own there, or the one for every display.
    func style(of widget: String, on display: String?) -> UkishimaWidgetStyle {
        if let display, let own = self.display(display).widgetStyles?[widget] { return own }
        return style(of: widget)
    }

    func width(of widget: String, on display: String?) -> UkishimaDockWidth {
        if let display, let raw = self.display(display).widgetWidths?[widget],
           let own = UkishimaDockWidth(rawValue: raw) { return own }
        return width(of: widget)
    }

    /// Every widget's width on one display, for laying out its dock.
    func widths(on display: String) -> [String: String] {
        widths.merging(self.display(display).widgetWidths ?? [:]) { _, own in own }
    }

    func hasOwnLook(_ widget: String, on display: String) -> Bool {
        let look = self.display(display)
        return look.widgetStyles?[widget] != nil || look.widgetWidths?[widget] != nil
    }

    /// On: the widget keeps its current look on this display and changes there
    /// apart from the others. Off: it follows every other display again.
    func setOwnLook(_ own: Bool, of widget: String, on display: String) {
        let style = self.style(of: widget), width = self.width(of: widget)
        update(display) { look in
            if own {
                look.widgetStyles = (look.widgetStyles ?? [:]).merging([widget: style]) { _, new in new }
                look.widgetWidths = (look.widgetWidths ?? [:]).merging([widget: width.rawValue]) { _, new in new }
            } else {
                look.widgetStyles?[widget] = nil
                look.widgetWidths?[widget] = nil
            }
        }
    }

    /// Changes the look where it applies: on this display if it has its own, else everywhere.
    func setStyle(of widget: String, on display: String?, _ change: (inout UkishimaWidgetStyle) -> Void) {
        guard let display, hasOwnLook(widget, on: display) else { return setStyle(of: widget, change) }
        var style = self.style(of: widget, on: display)
        change(&style)
        update(display) { $0.widgetStyles = ($0.widgetStyles ?? [:]).merging([widget: style]) { _, new in new } }
    }

    func setWidth(_ width: UkishimaDockWidth, of widget: String, on display: String?) {
        guard let display, hasOwnLook(widget, on: display) else { return setWidth(width, of: widget) }
        update(display) { $0.widgetWidths = ($0.widgetWidths ?? [:]).merging([widget: width.rawValue]) { _, new in new } }
    }

    /// The widgets Ukishima brings, by category, in the order the gallery shows them.
    /// Widgets in the gallery that Ukishima brings itself: none any more. Every
    /// widget comes from Ichiba as a blueprint; Trenner and Abstand are part of
    /// the dock and sit with its tools in the settings, not among the widgets.
    static let builtInWidgets: [(id: String, title: String, category: String)] = []

    private init() {
        let d = Self.defaults
        enabled = d.bool(forKey: "enabled")
        autoHide = d.bool(forKey: "autoHide")
        pinned = d.stringArray(forKey: "pinned") ?? Self.defaultPinned
        folders = d.data(forKey: "folders").flatMap { try? JSONDecoder().decode([UkishimaDockFolder].self, from: $0) } ?? []
        widths = d.dictionary(forKey: "widths") as? [String: String] ?? [:]
        toolbarTools = (d.stringArray(forKey: "toolbarTools")?.compactMap(UkishimaDockTool.init(rawValue:)))
            ?? UkishimaDockTool.defaults
        toolbarHiddenBefore = d.bool(forKey: "toolbarHidden")
        toolbarOn = d.dictionary(forKey: "toolbarOn") as? [String: Bool] ?? [:]
        appsOn = d.dictionary(forKey: "appsOn") as? [String: Bool] ?? [:]
        toolbarAppKeys = d.object(forKey: "toolbarAppKeys") as? Bool ?? true
        ichibaKey = d.object(forKey: "ichibaKey") as? Bool ?? true
        appBadges = d.object(forKey: "appBadges") as? Bool ?? true
        widgetStyles = d.data(forKey: "widgetStyles")
            .flatMap { try? JSONDecoder().decode([String: UkishimaWidgetStyle].self, from: $0) } ?? [:]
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
        // A new installation starts with a see-through bar of milk glass.
        if setups.isEmpty && lastLook.isEmpty && d.object(forKey: "widgetPages") == nil {
            template.backgroundOpacity = 0.3
            template.glass = true
        }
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
    /// Trenner and Abstand can be in the dock many times: each gets an id of its own.
    static func isLayoutPiece(_ widget: String) -> Bool {
        widget == "divider" || widget == "spacer" || widget.hasPrefix("divider.") || widget.hasPrefix("spacer.")
    }

    /// "divider" from the gallery becomes "divider.3f9a2c" in the dock; anything else stays as it is.
    static func instance(_ widget: String) -> String {
        widget == "divider" || widget == "spacer" ? "\(widget).\(UUID().uuidString.prefix(6).lowercased())" : widget
    }

    /// A widget added from the gallery: as itself the first time, as a copy
    /// ("clock#3f9a2c") when it is in the dock already. A copy starts with the
    /// look the gallery's "Anpassen" set, and changes apart from the others.
    func newCopy(of widget: String, on display: String) -> String {
        let widget = Self.instance(UkishimaWidgetID.base(widget))
        guard self.display(display).widgets.contains(widget) else { return widget }
        let copy = "\(widget)#\(UUID().uuidString.prefix(6).lowercased())"
        if let style = widgetStyles[widget] { widgetStyles[copy] = style }
        if let width = widths[widget] { widths[copy] = width }
        return copy
    }

    /// Built-in widgets that became blueprints from Ichiba: clocks and weather
    /// in 0.3, calendar, music, focus and system in 0.4. Every dock keeps them in
    /// place, with their looks and widths. Each widget moves once; the settings
    /// from before stay beside the new ones as "backup-<version>.*".
    func moveToBlueprints(_ all: [String: String]) {
        let d = Self.defaults
        var moved = Set(d.stringArray(forKey: "blueprintsMovedIDs") ?? [])
        if d.bool(forKey: "blueprintsMoved") {
            // 0.3 kept one flag for the clocks and weather widgets.
            moved.formUnion(["clock", "clock.minimal", "clock.matrix", "clock.segment", "flipclock",
                             "analogclock", "analogclock.modern", "analogclock.classic",
                             "weather", "weather.forecast", "weather.details", "weather.sun", "weather.horizon",
                             "weather.temp", "weather.symbol", "weather.wind", "weather.humidity"])
        }
        let map = all.filter { !moved.contains($0.key) }
        guard !map.isEmpty else { return }
        let backup = "backup-\(UkishimaVersion.current)"
        for key in ["widgetPages", "widgets", "setups", "lastLook", "widgetStyles", "widths"] {
            if let value = d.object(forKey: key), d.object(forKey: "\(backup).\(key)") == nil {
                d.set(value, forKey: "\(backup).\(key)")
            }
        }
        func rename(_ id: String) -> String {
            let base = UkishimaWidgetID.base(id)
            guard let target = map[base] else { return id }
            return "web.\(target)" + id.dropFirst(base.count)
        }
        func renameKeys<Value>(_ values: [String: Value]) -> [String: Value] {
            Dictionary(values.map { (rename($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        func move(_ look: UkishimaDockDisplay) -> UkishimaDockDisplay {
            var look = look
            look.widgetPages = look.widgetPages.map { $0.map(rename) }
            look.widgetStyles = look.widgetStyles.map { renameKeys($0) }
            look.widgetWidths = look.widgetWidths.map { renameKeys($0) }
            return look
        }
        template = move(template)
        d.set(template.widgetPages, forKey: "widgetPages")
        setups = setups.mapValues { $0.mapValues(move) }
        lastLook = lastLook.mapValues(move)
        widgetStyles = renameKeys(widgetStyles)
        widths = renameKeys(widths)
        d.set(Array(moved.union(map.keys)).sorted(), forKey: "blueprintsMovedIDs")
    }

    /// Takes a widget and all its copies out of every dock of every setup.
    func forget(_ widget: String) {
        var all = setups
        for (setup, displays) in all {
            for (display, var look) in displays {
                let before = look.widgets.count
                // Trenner and Abstand go as a whole family: "divider.3f9a2c" belongs to "divider".
                let family = widget == "divider" || widget == "spacer"
                look.widgetPages = look.widgetPages.map { page in
                    page.filter { id in
                        let base = UkishimaWidgetID.base(id)
                        return !(base == widget || (family && base.hasPrefix(widget + ".")))
                    }
                }
                if look.widgets.count != before {
                    look.tidy()
                    all[setup]?[display] = look
                }
            }
        }
        if all != setups { setups = all }
    }

    /// Adds a widget to the page shown now, again and again if wanted.
    func add(_ widget: String, on display: String) {
        let copy = newCopy(of: widget, on: display)
        let current = widgetPage[display] ?? 0
        update(display) { look in
            if look.widgetPages.isEmpty { look.widgetPages = [[copy]] }
            else { look.widgetPages[min(max(0, current), look.widgetPages.count - 1)].append(copy) }
        }
    }

    func toggleWidget(_ widget: String, on display: String) {
        let widget = Self.instance(widget)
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

    /// Puts the widget on a page of the display's dock; the page after the last is a new one.
    func place(_ widget: String, onPage page: Int, on display: String) {
        if !self.display(display).widgets.contains(widget) {
            update(display) { look in
                if look.widgetPages.isEmpty || look.widgetPages == [[]] { look.widgetPages = [[]] }
                if page >= look.widgetPages.count { look.widgetPages.append([widget]) } else { look.widgetPages[page].append(widget) }
                look.tidy()
            }
            widgetPage[display] = min(page, self.display(display).widgetPages.count - 1)
        } else {
            moveWidget(widget, toPage: page, on: display)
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
    /// Puts a widget on a page at a position, from anywhere: the gallery, its
    /// own page or another one. A page past the last starts a new page.
    func insert(_ widget: String, onPage page: Int, at index: Int, on display: String) {
        // From the gallery or the tools it is new; from a page it moves.
        let widget = widget.hasPrefix(UkishimaWidgetID.newPrefix)
            ? newCopy(of: String(widget.dropFirst(UkishimaWidgetID.newPrefix.count)), on: display)
            : Self.instance(widget)
        update(display) { look in
            var pages = look.widgetPages
            var target = page, position = index
            if let from = pages.firstIndex(where: { $0.contains(widget) }), let at = pages[from].firstIndex(of: widget) {
                pages[from].remove(at: at)
                if from == target, at < position { position -= 1 }
            }
            if target >= pages.count { pages.append([]); target = pages.count - 1 }
            pages[target].insert(widget, at: min(max(0, position), pages[target].count))
            look.widgetPages = pages
            look.tidy()
        }
        widgetPage[display] = min(page, self.display(display).widgetPages.count - 1)
    }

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
        startGuard()
    }

    nonisolated(unsafe) private static var guardStarted = false

    /// A small process apart from Ukishima. When Ukishima is gone, whether it
    /// quit, crashed or was forced to quit, and the system dock is still hidden,
    /// it puts back the choices from before and restarts the system dock.
    private static func startGuard() {
        guard !guardStarted else { return }
        let defaults = UkishimaDockSettings.defaults
        guard let before = defaults.object(forKey: savedAutohide) as? Bool else { return }
        let delayBefore = defaults.object(forKey: savedDelay) as? Double ?? noDelay
        guardStarted = true
        let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 2; done
            case "$(defaults read com.apple.dock autohide-delay 2>/dev/null)" in
              1000|1000.0) ;;
              *) exit 0 ;;
            esac
            defaults write com.apple.dock autohide -bool "$2"
            if [ "$3" = "none" ]; then defaults delete com.apple.dock autohide-delay
            else defaults write com.apple.dock autohide-delay -float "$3"; fi
            killall Dock
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "ukishima-dock-guard",
                             String(ProcessInfo.processInfo.processIdentifier),
                             before ? "true" : "false",
                             delayBefore == noDelay ? "none" : String(delayBefore)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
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
        /// A shrink waits for the bar's own animation, so the window never cuts it off.
        var pendingShrink: DispatchWorkItem?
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
        // Clocks and weather come as blueprints with Ukishima; the docks move over to them once.
        UkishimaBlueprints.installBundled()
        let installed = Set(UkishimaWidgetStore.shared.widgets.map(\.id))
        UkishimaDockSettings.shared.moveToBlueprints(UkishimaBlueprints.replacements().filter { installed.contains($0.value) })
        IchibaAutoUpdate.shared.start()
        UkishimaDockBadges.shared.update(enabled: UkishimaDockSettings.shared.appBadges)
        // Apps installed before mini widgets existed bring theirs now.
        DispatchQueue.main.async { UkishimaWebAppWindows.shared.placeMiniWidgets() }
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
        // The system's window shadow follows the bar's rounded shape and lifts it off the desktop.
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        return panel
    }

    fileprivate func resize(_ size: CGSize, screen number: Int) {
        guard let placement = placements[number], size.width > 0, size.height > 0 else { return }
        placement.pendingShrink?.cancel()
        placement.pendingShrink = nil
        guard size != placement.size else { return }
        // Only the length changes, as when turning to a shorter widget page: the
        // bar animates in, so the window follows once it has arrived.
        let vertical = edge(of: number).isVertical
        let shorter = vertical
            ? size.width == placement.size.width && size.height < placement.size.height
            : size.height == placement.size.height && size.width < placement.size.width
        if shorter {
            let work = DispatchWorkItem { [weak placement] in
                MainActor.assumeIsolated {
                    guard let placement else { return }
                    placement.size = size
                    placement.pendingShrink = nil
                    UkishimaDockController.shared.place(number)
                }
            }
            placement.pendingShrink = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
            return
        }
        placement.size = size
        place(number)
    }

    private func screen(_ number: Int) -> NSScreen? {
        NSScreen.screens.first { $0.ukishimaNumber == number }
    }

    /// Where the dock of a display sits when shown, for panels placed beside it.
    func dockFrame(of display: String) -> NSRect? {
        for number in placements.keys {
            if let screen = screen(number), UkishimaDockSettings.displayID(screen) == display {
                return frame(for: number, visible: true)
            }
        }
        return nil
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
        placement.panel.invalidateShadow()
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
            // A dock being edited stays out, with its strip of widgets above it.
            let editing = UkishimaDockEditor.shared.isEditing(UkishimaDockSettings.displayID(screen))
            if atEdge || overDock || editing { placement.lastNearEdge = Date() }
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

    /// The Dock entry in the menu bar menu: on or off, and the way to its settings.
    func menuItem() -> NSMenuItem {
        let settings = UkishimaDockSettings.shared
        let item = NSMenuItem(title: "Dock", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        let show = NSMenuItem(title: "Ukishima-Dock anzeigen", action: #selector(toggleEnabled), keyEquivalent: "")
        show.target = self
        show.state = settings.enabled ? .on : .off
        menu.addItem(show)
        let open = NSMenuItem(title: "Dock-Einstellungen …", action: #selector(openSettings), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        let switchItem = NSMenuItem(title: "Zum System-Dock wechseln", action: #selector(switchToSystemDock), keyEquivalent: "")
        switchItem.target = self
        switchItem.isEnabled = settings.enabled
        switchItem.toolTip = "Zurück geht es mit einem Klick auf das Ukishima-Symbol im System-Dock."
        menu.addItem(switchItem)
        item.submenu = menu
        return item
    }

    @objc private func toggleEnabled() {
        if !UkishimaDockSettings.shared.enabled, UkishimaDockSwitch.inSystemDock {
            UkishimaDockSwitch.toUkishimaDock()
        } else {
            UkishimaDockSettings.shared.enabled.toggle()
        }
    }
    @objc private func openSettings() { UkishimaDockSettingsRoute.open() }
    @objc private func switchToSystemDock() { UkishimaDockSwitch.toSystemDock() }
}

extension NSScreen {
    /// The display's number, stable while it stays connected.
    var ukishimaNumber: Int {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
    }
}
