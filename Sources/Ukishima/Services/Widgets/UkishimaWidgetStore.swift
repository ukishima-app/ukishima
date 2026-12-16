// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Foundation

/// The manifest.json at the root of every widget folder.
struct UkishimaWidgetManifest: Codable, Equatable {
    let id: String
    let name: String
    var version: String?
    var entry: String?
    var sizes: [String]?
    var permissions: [String]?
    var settings: [UkishimaWidgetSetting]?
    /// One or two sentences for Ichiba.
    var description: String?
    /// Where the widget fits: "notch", "desktop". Notch only when missing.
    var places: [String]?
    /// Three sample lines (label, value, label) for Ichiba's preview.
    var preview: [String]?
    /// What changed in this version, for Ichiba.
    var changes: String?
    /// Where it belongs among the dock's widgets: "Uhr", "Kalender", "Wetter" and so on.
    var category: String?
    /// "app" for a web app that runs in its own window. A widget without it.
    var kind: String?
    /// Starting size of an app's window: [width, height] in points.
    var window: [Double]?
    /// An app's mini widget: a second HTML file in its folder. It goes into the
    /// dock like any widget and opens the app above the dock with host.app.open().
    var widget: String?
    /// Sizes of the mini widget, as in `sizes`.
    var widgetSizes: [String]?
    /// The app's icon, a file in its folder.
    var icon: String?
    /// A picture of the app for Ichiba, a file in its folder.
    var screenshot: String?
    /// Blueprint: the data services it reads, such as "weather" or "time".
    var data: [String]?
    /// Blueprint: width in the dock for narrow, normal and wide, in points at an icon size of 56.
    var dockWidths: [Double]?
    /// Blueprint: height in a vertical dock as a multiple of the icon size.
    var dockHeight: Double?
    /// Blueprint: offers the colour of the sky as its tile.
    var tintable: Bool?
    /// Blueprint: what a click does, "forecast" for the weather forecast.
    var tap: String?
    /// Blueprint: the widget Ukishima brought itself before, which this one replaces.
    var builtIn: String?
    /// The oldest Ukishima version that can show it, such as "0.3.0".
    var minAppVersion: String?

    var isApp: Bool { kind == "app" }
    /// A blueprint widget: Ukishima draws it natively from its blueprint.json.
    var isBlueprint: Bool { kind == "blueprint" }

    var entryFile: String { entry ?? (isBlueprint ? "blueprint.json" : "index.html") }

    /// Whether this Ukishima is new enough for it.
    var fitsThisVersion: Bool { UkishimaVersion.fits(minAppVersion) }

    /// The first size the widget lists; medium when it lists none.
    var size: UkishimaWidgetSize { UkishimaWidgetSize(rawValue: sizes?.first ?? "") ?? .medium }

    /// Hosts from "network:<host>" permissions. Everything else stays blocked.
    var networkHosts: [String] {
        (permissions ?? []).compactMap { permission in
            permission.hasPrefix("network:") ? String(permission.dropFirst("network:".count)) : nil
        }
    }

    func allows(_ permission: String) -> Bool {
        (permissions ?? []).contains(permission)
    }
}

/// A value the user sets for a widget in Ukishima's settings.
struct UkishimaWidgetSetting: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case text, choice, toggle
    }

    let key: String
    let label: String
    let type: Kind
    var options: [String]?
    var defaultValue: UkishimaWidgetSettingValue?
    /// Example text shown in an empty text field.
    var placeholder: String?

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, label, type, options, placeholder
        case defaultValue = "default"
    }
}

/// Text for text and choice settings, a flag for toggles.
enum UkishimaWidgetSettingValue: Codable, Equatable {
    case text(String)
    case flag(Bool)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let text): try container.encode(text)
        case .flag(let flag): try container.encode(flag)
        }
    }

    var json: Any {
        switch self {
        case .text(let text): return text
        case .flag(let flag): return flag
        }
    }

    var text: String {
        switch self {
        case .text(let text): return text
        case .flag(let flag): return flag ? "true" : "false"
        }
    }

    var flag: Bool {
        switch self {
        case .text(let text): return text == "true"
        case .flag(let flag): return flag
        }
    }
}

/// The running Ukishima's version, compared with a package's minAppVersion.
enum UkishimaVersion {
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    static func fits(_ minimum: String?) -> Bool {
        guard let minimum, !minimum.isEmpty else { return true }
        return current.compare(minimum, options: .numeric) != .orderedAscending
    }
}

/// Fixed sizes keep widgets side by side on one line.
enum UkishimaWidgetSize: String {
    case small, medium, large

    /// Width as a multiple of the page height.
    var aspect: CGFloat {
        switch self {
        case .small: return 1
        case .medium: return 2
        case .large: return 3
        }
    }
}

struct UkishimaWidget: Identifiable, Equatable {
    let manifest: UkishimaWidgetManifest
    let folder: URL
    /// Set on an app's mini widget: the app it belongs to. It shares the app's
    /// storage and settings. Never read from a manifest, so no package can claim another's data.
    var appID: String? = nil

    var id: String { manifest.id }
    var entryURL: URL { folder.appendingPathComponent(manifest.entryFile).standardizedFileURL }
}

/// Reads installed widgets from ~/Library/Application Support/Ukishima/Widgets.
final class UkishimaWidgetStore: ObservableObject {
    static let shared = UkishimaWidgetStore()

    @Published private(set) var widgets: [UkishimaWidget] = []
    /// Web apps from Ichiba. They live in their own folder and never show up as widgets.
    @Published private(set) var apps: [UkishimaWidget] = []
    /// One line per folder that could not be loaded, for the empty state.
    @Published private(set) var problems: [String] = []
    /// Bumped whenever a setting changes, so open widgets reload with it.
    @Published private(set) var settingsRevision = 0

    /// Widget storage and settings, apart from the app's own preferences.
    static let defaults = UserDefaults(suiteName: "de.jblab.ukishima.widgets") ?? .standard

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Ukishima", isDirectory: true)
            .appendingPathComponent("Widgets", isDirectory: true)
    }

    static var appsFolder: URL {
        folder.deletingLastPathComponent().appendingPathComponent("Apps", isDirectory: true)
    }

    /// A widget or an app with this ID.
    func installed(id: String) -> UkishimaWidget? {
        widgets.first { $0.id == id && $0.appID == nil } ?? apps.first { $0.id == id }
    }

    private init() {
        reload()
        // After init: removing goes through `shared`, which is still being made here.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { UkishimaWidgetStore.shared.retireBuiltInDuplicates() }
        }
    }

    /// Widgets that Ukishima now brings itself. Copies installed from the
    /// catalog earlier are removed once, together with their place in the dock.
    private static let retired: Set<String> = ["de.jblab.widgets.uhr", "de.jblab.widgets.wetter"]

    @MainActor
    private func retireBuiltInDuplicates() {
        let old = widgets.filter { Self.retired.contains($0.id) }
        guard !old.isEmpty else { return }
        for widget in old {
            try? UkishimaWidgetInstaller.remove(widget)
            UkishimaDockSettings.shared.forget("web.\(widget.id)")
        }
    }

    func reload() {
        let widgetScan = Self.scan(Self.folder, apps: false)
        let appScan = Self.scan(Self.appsFolder, apps: true)
        let issues = widgetScan.issues + appScan.issues
        let all = widgetScan.found + appScan.found.compactMap(Self.miniWidget)
        if widgets != all { widgets = all }
        if apps != appScan.found { apps = appScan.found }
        if problems != issues { problems = issues }
    }

    /// The widget an app brings for the dock and the notch, under the ID "<app>.mini".
    private static func miniWidget(of app: UkishimaWidget) -> UkishimaWidget? {
        guard let file = app.manifest.widget else { return nil }
        let m = app.manifest
        let manifest = UkishimaWidgetManifest(
            id: m.id + ".mini", name: m.name, version: m.version, entry: file,
            sizes: m.widgetSizes ?? ["medium"], permissions: m.permissions, settings: m.settings,
            description: m.description, places: ["desktop", "notch"], preview: m.preview, category: "Apps")
        let widget = UkishimaWidget(manifest: manifest, folder: app.folder, appID: app.id)
        guard widget.entryURL.path.hasPrefix(widget.folder.path + "/"),
              FileManager.default.fileExists(atPath: widget.entryURL.path) else { return nil }
        return widget
    }

    /// Reads one folder. Widgets and apps each only count in their own folder.
    private static func scan(_ base: URL, apps: Bool) -> (found: [UkishimaWidget], issues: [String]) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        let entries = (try? fileManager.contentsOfDirectory(at: base, includingPropertiesForKeys: nil,
                                                             options: [.skipsHiddenFiles])) ?? []
        var found: [UkishimaWidget] = []
        var issues: [String] = []
        for directory in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let manifestURL = directory.appendingPathComponent("manifest.json")
            guard fileManager.fileExists(atPath: manifestURL.path) else { continue }
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(UkishimaWidgetManifest.self, from: data) else {
                issues.append("\(directory.lastPathComponent): manifest.json ist ungültig")
                continue
            }
            guard manifest.fitsThisVersion else {
                issues.append("\(directory.lastPathComponent): braucht Ukishima \(manifest.minAppVersion ?? "")")
                continue
            }
            guard manifest.isApp == apps else {
                issues.append("\(directory.lastPathComponent): liegt im falschen Ordner")
                continue
            }
            let widget = UkishimaWidget(manifest: manifest, folder: directory.standardizedFileURL)
            // The entry must stay inside its own folder.
            guard widget.entryURL.path.hasPrefix(widget.folder.path + "/"),
                  fileManager.fileExists(atPath: widget.entryURL.path) else {
                issues.append("\(directory.lastPathComponent): \(manifest.entryFile) fehlt")
                continue
            }
            guard !found.contains(where: { $0.id == widget.id }) else {
                issues.append("\(directory.lastPathComponent): ID \(widget.id) ist doppelt")
                continue
            }
            found.append(widget)
        }
        return (found, issues)
    }

    private func settingKey(_ widget: UkishimaWidget, _ setting: UkishimaWidgetSetting) -> String {
        "settings.\(widget.id).\(setting.key)"
    }

    /// The stored value, else the manifest's default, else empty.
    func value(of setting: UkishimaWidgetSetting, for widget: UkishimaWidget) -> UkishimaWidgetSettingValue {
        let stored = Self.defaults.object(forKey: settingKey(widget, setting))
        if let flag = stored as? Bool { return .flag(flag) }
        if let text = stored as? String { return .text(text) }
        if let fallback = setting.defaultValue { return fallback }
        switch setting.type {
        case .toggle: return .flag(false)
        case .choice: return .text(setting.options?.first ?? "")
        case .text: return .text("")
        }
    }

    func setValue(_ value: UkishimaWidgetSettingValue, of setting: UkishimaWidgetSetting, for widget: UkishimaWidget) {
        guard value != self.value(of: setting, for: widget) else { return }
        switch value {
        case .text(let text): Self.defaults.set(text, forKey: settingKey(widget, setting))
        case .flag(let flag): Self.defaults.set(flag, forKey: settingKey(widget, setting))
        }
        settingsRevision += 1
    }

    /// Removes everything the widget stored: its settings and host.storage values.
    func forgetData(of id: String) {
        let prefixes = ["settings.\(id).", "\(id)."]
        for key in Self.defaults.dictionaryRepresentation().keys where prefixes.contains(where: { key.hasPrefix($0) }) {
            Self.defaults.removeObject(forKey: key)
        }
        settingsRevision += 1
    }

    func openFolder() {
        reload()
        NSWorkspace.shared.open(Self.folder)
    }
}
