// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Foundation

/// Keeps the widgets and apps installed from Ichiba current without a new
/// Ukishima release: at launch and every few hours it reads the catalog and
/// installs newer versions, each one on its own, so one failing package does
/// not hold back the others. Every item can be left out in its Ichiba page. An update that asks for other rights
/// is left for Ichiba, where it waits to be confirmed. Packages are checked
/// against the catalog's checksum, as with every install.
@MainActor
final class IchibaAutoUpdate {
    static let shared = IchibaAutoUpdate()

    /// Off in the settings, widgets only update from Ichiba.
    static let key = "ichibaAutoUpdate"
    static var isOn: Bool {
        get { UkishimaDockSettings.defaults.object(forKey: key) as? Bool ?? true }
        set { UkishimaDockSettings.defaults.set(newValue, forKey: key) }
    }

    /// One item left out stays on its version until it is updated in Ichiba.
    static func isOn(for id: String) -> Bool {
        UkishimaDockSettings.defaults.object(forKey: itemKey(id)) as? Bool ?? true
    }

    static func setOn(_ on: Bool, for id: String) {
        UkishimaDockSettings.defaults.set(on, forKey: itemKey(id))
    }

    private static func itemKey(_ id: String) -> String { "\(key).\(id)" }

    private let model = IchibaModel()
    private var timer: Timer?
    private var running = false
    private static let every: TimeInterval = 4 * 60 * 60

    func start() {
        guard timer == nil else { return }
        // A little after launch, so the first start stays quick.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { Task { await IchibaAutoUpdate.shared.run() } }
        timer = Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { _ in
            Task { await IchibaAutoUpdate.shared.run() }
        }
    }

    func run() async {
        guard Self.isOn, !running else { return }
        running = true
        defer { running = false }
        await model.load()
        guard case .loaded = model.state else { return }
        var updated = false
        // The installed list shows widgets or apps, so both are read.
        var due: [IchibaItem] = []
        for kind in [IchibaInstalledKind.widgets, .apps] {
            model.installedKind = kind
            due += model.items(for: .installed)
        }
        for item in due where item.status == .update && Self.isOn(for: item.id) {
            guard let installed = item.installed,
                  Set(installed.manifest.permissions ?? []) == Set(item.permissions) else { continue }
            await model.install(item)
            updated = true
        }
        if updated { UkishimaWidgetStore.shared.reload() }
    }
}
