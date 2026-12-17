// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Foundation

/// Installs .jbwidget packages (zip archives) after the user has seen and
/// confirmed the permissions the widget asks for, and removes them again.
@MainActor
enum UkishimaWidgetInstaller {
    nonisolated static let fileExtension = "jbwidget"

    nonisolated static func isWidgetPackage(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == fileExtension
    }

    /// Packages opened from Finder or chosen in Ichiba with "Datei installieren".
    /// The user confirms the rights first; afterwards Ichiba shows the widget.
    static func install(_ packages: [URL]) {
        var lastInstalled: String?
        for package in packages {
            do {
                if let id = try install(package, check: { manifest, existing in
                    confirm(manifest, replacing: existing)
                }) {
                    lastInstalled = id
                }
            } catch {
                inform(title: "Nicht installiert", text: error.localizedDescription, style: .warning)
            }
        }
        if let lastInstalled {
            IchibaWindowController.shared.show(tab: .installed, detail: lastInstalled)
        }
    }

    /// A package downloaded from the Ichiba catalog. The user already saw the
    /// rights in Ichiba, so the package has to match the catalog entry exactly.
    static func installFromCatalog(_ package: URL, expected: UkishimaWidgetManifest) throws {
        _ = try install(package) { manifest, _ in
            guard manifest.id == expected.id, manifest.version == expected.version,
                  manifest.isApp == expected.isApp else {
                throw InstallError(message: "Das geladene Paket passt nicht zum Katalog (ID oder Version weichen ab).")
            }
            guard Set(manifest.permissions ?? []) == Set(expected.permissions ?? []) else {
                throw InstallError(message: "Das Paket verlangt andere Rechte, als der Katalog angibt. Es wurde nicht installiert.")
            }
            return true
        }
    }

    /// Deletes the widget folder and everything the widget stored.
    static func remove(_ widget: UkishimaWidget) throws {
        let store = UkishimaWidgetStore.shared
        let folder = widget.folder.standardizedFileURL
        let home = widget.manifest.isApp ? UkishimaWidgetStore.appsFolder : UkishimaWidgetStore.folder
        guard folder.path.hasPrefix(home.standardizedFileURL.path + "/") else {
            throw InstallError(message: "„\(widget.manifest.name)“ liegt nicht in Ukishimas Ordner und wird nicht gelöscht.")
        }
        if widget.manifest.isApp {
            UkishimaWebAppWindows.shared.close(id: widget.id)
            UkishimaWebAppWindows.shared.removeFromDock(widget.id)
        }
        defer { if widget.manifest.isApp { UkishimaWebAppWindows.shared.placeMiniWidgets() } }
        try FileManager.default.removeItem(at: folder)
        store.forgetData(of: widget.id)
        store.reload()
    }

    struct InstallError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Unpacks and checks a package, asks `check`, then copies it into the
    /// widget folder. Returns the widget ID, or nil when `check` said no.
    private static func install(_ package: URL,
                                check: (UkishimaWidgetManifest, UkishimaWidget?) throws -> Bool) throws -> String? {
        let fileManager = FileManager.default
        let temp = fileManager.temporaryDirectory
            .appendingPathComponent("ukishima-widget-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: temp) }

        try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
        try unpack(package, into: temp)
        try rejectLinks(in: temp)
        guard let root = packageRoot(in: temp) else {
            throw InstallError(message: "Im Paket fehlt die manifest.json.")
        }
        let manifestData = try Data(contentsOf: root.appendingPathComponent("manifest.json"))
        guard let manifest = try? JSONDecoder().decode(UkishimaWidgetManifest.self, from: manifestData) else {
            throw InstallError(message: "Die manifest.json ist ungültig. Pflichtfelder sind id und name.")
        }
        guard isValidID(manifest.id) else {
            throw InstallError(message: "Die ID „\(manifest.id)“ ist ungültig. Erlaubt sind Buchstaben, Ziffern, Punkt, Bindestrich und Unterstrich.")
        }
        guard manifest.fitsThisVersion else {
            throw InstallError(message: "„\(manifest.name)“ braucht Ukishima \(manifest.minAppVersion ?? "") oder neuer.")
        }
        let entry = root.appendingPathComponent(manifest.entryFile).standardizedFileURL
        guard entry.path.hasPrefix(root.standardizedFileURL.path + "/"),
              fileManager.fileExists(atPath: entry.path) else {
            throw InstallError(message: "Die Start-Datei \(manifest.entryFile) fehlt im Paket.")
        }

        let store = UkishimaWidgetStore.shared
        store.reload()
        let existing = store.installed(id: manifest.id)
        if let existing, existing.manifest.isApp != manifest.isApp {
            throw InstallError(message: "Unter der ID „\(manifest.id)“ ist schon \(existing.manifest.isApp ? "eine App" : "ein Widget") installiert.")
        }
        guard try check(manifest, existing) else { return nil }

        let home = manifest.isApp ? UkishimaWidgetStore.appsFolder : UkishimaWidgetStore.folder
        try fileManager.createDirectory(at: home, withIntermediateDirectories: true)
        let target = home.appendingPathComponent(manifest.id, isDirectory: true)
        if let existing, existing.folder.standardizedFileURL != target.standardizedFileURL {
            try fileManager.removeItem(at: existing.folder)
        }
        if fileManager.fileExists(atPath: target.path) {
            try fileManager.removeItem(at: target)
        }
        try fileManager.copyItem(at: root, to: target)
        store.reload()
        // An app's mini widget comes with it, into the dock of the main display.
        if manifest.isApp { UkishimaWebAppWindows.shared.placeMiniWidgets() }
        return manifest.id
    }

    private static func unpack(_ package: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", package.path, folder.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw InstallError(message: "Die Datei ist kein gültiges Widget-Paket (ZIP-Archiv).")
        }
    }

    /// Links could point outside the widget folder, so packages may not contain any.
    private static func rejectLinks(in folder: URL) throws {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return }
        for case let url as URL in walker {
            if (try? url.resourceValues(forKeys: Set(keys)).isSymbolicLink) == true {
                throw InstallError(message: "Das Paket enthält Verknüpfungen. Widgets dürfen nur echte Dateien enthalten.")
            }
        }
    }

    /// The manifest sits at the top of the archive or inside one folder.
    private static func packageRoot(in folder: URL) -> URL? {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) { return folder }
        let children = ((try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                               options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.lastPathComponent != "__MACOSX" }
        guard children.count == 1,
              fileManager.fileExists(atPath: children[0].appendingPathComponent("manifest.json").path) else { return nil }
        return children[0]
    }

    private static func isValidID(_ id: String) -> Bool {
        guard (3...100).contains(id.count), !id.hasPrefix(".") else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        return id.unicodeScalars.allSatisfy { allowed.contains($0) && $0.isASCII }
    }

    /// Plain-language lines for every permission, so the user knows what they allow.
    nonisolated static func permissionLines(for manifest: UkishimaWidgetManifest) -> [String] {
        // A blueprint has no code and no network: it only shows what Ukishima gives it.
        if manifest.isBlueprint {
            let names = ["weather": "das Wetter für deinen Ort anzeigen", "time": "Uhrzeit und Datum anzeigen",
                         "calendar": "deine Termine anzeigen", "music": "den laufenden Titel anzeigen und steuern",
                         "system": "Systemwerte anzeigen (CPU, Arbeitsspeicher, Akku, Speicherplatz, Netzwerk)"]
            let lines = (manifest.data ?? []).map { names[$0] ?? "„\($0)“ anzeigen (kennt dieses Ukishima noch nicht)" }
            return lines.isEmpty ? ["nur sich selbst zeigen"] : lines
        }
        var lines = ["eigene Einstellungen speichern"]
        for permission in manifest.permissions ?? [] {
            switch permission {
            case "media": lines.append("den laufenden Musiktitel lesen")
            case "system": lines.append("Systemwerte lesen (CPU, Arbeitsspeicher, Temperaturzustand)")
            default:
                if permission.hasPrefix("network:") {
                    lines.append("Daten von \(permission.dropFirst("network:".count)) laden")
                } else {
                    lines.append("unbekanntes Recht „\(permission)“ (wird ignoriert)")
                }
            }
        }
        return lines
    }

    private static func confirm(_ manifest: UkishimaWidgetManifest, replacing existing: UkishimaWidget?) -> Bool {
        let alert = NSAlert()
        let version = manifest.version.map { " \($0)" } ?? ""
        if let existing {
            let oldVersion = existing.manifest.version ?? "?"
            alert.messageText = "„\(manifest.name)“ aktualisieren?"
            alert.informativeText = "Installiert ist Version \(oldVersion), das Paket enthält Version\(version.isEmpty ? " ?" : version).\n\n"
        } else {
            alert.messageText = "„\(manifest.name)“\(version) installieren?"
            alert.informativeText = ""
        }
        alert.informativeText += (manifest.isApp ? "Die App darf:\n" : "Das Widget darf:\n") + permissionLines(for: manifest).map { "• \($0)" }.joined(separator: "\n")
        alert.addButton(withTitle: existing == nil ? "Installieren" : "Aktualisieren")
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func inform(title: String, text: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        _ = alert.runModal()
    }
}
