// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Foundation

/// Blueprint widgets: packages from Ichiba that Ukishima draws natively from
/// their blueprint.json. In the dock they sit as "web.<id>", like web widgets.
enum UkishimaBlueprints {
    /// The blueprint behind a dock entry, or nil.
    static func widget(for dockID: String) -> UkishimaWidget? {
        let base = UkishimaWidgetID.base(dockID)
        guard base.hasPrefix("web.") else { return nil }
        return UkishimaWidgetStore.shared.widgets.first { $0.manifest.isBlueprint && "web.\($0.id)" == base }
    }

    /// The widget Ukishima brought itself before, which the blueprint in this dock entry replaces.
    static func builtIn(for dockID: String) -> String? {
        widget(for: dockID)?.manifest.builtIn
    }

    /// Width in the dock from the blueprint's manifest, at the given icon size.
    /// One that stands for a built-in widget stacks into two rows in a roomy
    /// dock like it, so it needs less width there.
    static func dockWidth(_ dockID: String, _ width: UkishimaDockWidth, icon: CGFloat) -> CGFloat? {
        guard let manifest = widget(for: dockID)?.manifest,
              let widths = manifest.dockWidths, widths.count == 3 else { return nil }
        let index = UkishimaDockWidth.allCases.firstIndex(of: width) ?? 1
        let stacks = manifest.builtIn.map { DockWidgetWidths.stacks($0, width, icon: icon) } ?? false
        return (CGFloat(widths[index]) * icon / 56 * (stacks ? 0.62 : 1)).rounded()
    }

    /// The widgets Ukishima draws as a whole, which a blueprint can name with
    /// "native": everything it brought itself except divider and spacer.
    static let nativeViews: Set<String> = [
        "clock", "clock.minimal", "clock.matrix", "clock.segment", "flipclock",
        "analogclock", "analogclock.modern", "analogclock.classic",
        "date", "agenda", "upcoming", "events", "daybrowser", "month", "minimonth", "monthdots", "year",
        "weather", "weather.forecast", "weather.details", "weather.sun", "weather.horizon",
        "weather.temp", "weather.symbol", "weather.wind", "weather.humidity",
        "music", "music.vinyl", "music.tape", "music.coverplayer", "music.compact", "music.cover",
        "timer", "cpu", "cpu.chart", "ram", "ram.chart", "battery", "disk", "network",
    ]

    static func dockHeight(_ dockID: String) -> CGFloat? {
        guard let widget = widget(for: dockID) else { return nil }
        return CGFloat(widget.manifest.dockHeight ?? 1)
    }

    // MARK: Documents

    /// A blueprint.json as read: its layouts, the newest format it needs.
    struct Document {
        let formatVersion: Int
        let layouts: [[String: Any]]
    }

    /// The newest blueprint format this Ukishima understands.
    static let formatVersion = 1

    nonisolated(unsafe) private static var cache: [String: Document] = [:]
    private static let lock = NSLock()

    /// The blueprint of a widget; nil when the file is missing, broken, too big or too new.
    static func document(of widget: UkishimaWidget) -> Document? {
        let key = "\(widget.folder.path)|\(widget.manifest.version ?? "")"
        lock.lock(); defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        guard let data = try? Data(contentsOf: widget.entryURL), data.count <= 256 * 1024,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let layouts = root["layouts"] as? [[String: Any]], !layouts.isEmpty else { return nil }
        let version = root["formatVersion"] as? Int ?? 1
        guard version <= formatVersion else { return nil }
        let document = Document(formatVersion: version, layouts: layouts)
        cache[key] = document
        return document
    }

    // MARK: Bundled blueprints

    /// The blueprints that come with Ukishima. Each is put in once, so the dock
    /// has them without the internet; afterwards Ichiba keeps them current, and
    /// one that was uninstalled stays away.
    @MainActor
    static func installBundled() {
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("Blueprints", isDirectory: true) else { return }
        let fileManager = FileManager.default
        let folders = (try? fileManager.contentsOfDirectory(at: base, includingPropertiesForKeys: nil,
                                                             options: [.skipsHiddenFiles])) ?? []
        let store = UkishimaWidgetStore.shared
        let defaults = UkishimaWidgetStore.defaults
        var changed = false
        for folder in folders {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
                  let manifest = try? JSONDecoder().decode(UkishimaWidgetManifest.self, from: data),
                  manifest.isBlueprint else { continue }
            let key = "blueprintBundled.\(manifest.id)"
            guard defaults.string(forKey: key) == nil else { continue }
            defaults.set(manifest.version ?? "", forKey: key)
            if let installed = store.widgets.first(where: { $0.id == manifest.id }),
               (installed.manifest.version ?? "0").compare(manifest.version ?? "0", options: .numeric) != .orderedAscending {
                continue
            }
            let target = UkishimaWidgetStore.folder.appendingPathComponent(manifest.id, isDirectory: true)
            try? fileManager.createDirectory(at: UkishimaWidgetStore.folder, withIntermediateDirectories: true)
            try? fileManager.removeItem(at: target)
            if (try? fileManager.copyItem(at: folder, to: target)) != nil { changed = true }
        }
        if changed { store.reload() }
    }

    /// Built-in widget → the blueprint that replaces it, from the bundled manifests.
    static func replacements() -> [String: String] {
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("Blueprints", isDirectory: true) else { return [:] }
        let folders = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil,
                                                                     options: [.skipsHiddenFiles])) ?? []
        var map: [String: String] = [:]
        for folder in folders {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
                  let manifest = try? JSONDecoder().decode(UkishimaWidgetManifest.self, from: data),
                  manifest.isBlueprint, let old = manifest.builtIn else { continue }
            map[old] = manifest.id
        }
        return map
    }
}
