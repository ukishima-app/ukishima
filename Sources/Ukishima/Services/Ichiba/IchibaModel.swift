// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// index.json of the public catalog repository ukishima-app/widgets.
struct IchibaIndex: Codable {
    var version: Int
    var widgets: [IchibaEntry]
    var apps: [IchibaEntry]?
    /// Blueprint widgets, in a list of their own: Ukishima before 0.3 never reads it.
    var blueprints: [IchibaEntry]?
}

/// One widget or web app in the catalog. `package` is relative to the catalog base URL.
struct IchibaEntry: Codable, Equatable {
    let id: String
    let name: String
    let version: String
    var publisher: String?
    var description: String?
    var permissions: [String]?
    var places: [String]?
    var preview: [String]?
    var changes: String?
    /// "app" for entries in the catalog's apps list.
    var kind: String?
    /// A picture of the app, relative to the catalog base URL.
    var screenshot: String?
    /// The oldest Ukishima version that can show it.
    var minAppVersion: String?
    /// Blueprint: the data it reads, such as "weather".
    var data: [String]?
    let package: String
    let sha256: String

    var manifest: UkishimaWidgetManifest {
        UkishimaWidgetManifest(id: id, name: name, version: version, permissions: permissions, kind: kind)
    }
}

/// The two lists under "Installiert".
enum IchibaInstalledKind: String, CaseIterable, Identifiable {
    case widgets, apps
    var id: String { rawValue }
    var title: String { self == .widgets ? "Widgets" : "Apps" }
}

enum IchibaTab: String, CaseIterable, Identifiable {
    case widgets, apps, installed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .widgets: return "Widgets"
        case .apps: return "Apps"
        case .installed: return "Installiert"
        }
    }
}

/// What a card or the detail view shows: a catalog entry, an installed
/// widget, or both.
struct IchibaItem: Identifiable, Equatable {
    enum Status { case available, update, installed }

    let id: String
    let name: String
    let publisher: String?
    let description: String?
    let permissions: [String]
    let places: [String]
    let preview: [String]
    let changes: String?
    let catalogVersion: String?
    let installed: UkishimaWidget?
    let entry: IchibaEntry?
    let isApp: Bool
    /// The picture Ichiba shows instead of the sample lines: from the installed
    /// folder, else from the catalog.
    let screenshotURL: URL?

    /// "Das Widget" or "Die App", for sentences about this item.
    var subject: String { isApp ? "Die App" : "Das Widget" }

    var installedVersion: String? { installed.map { $0.manifest.version ?? "?" } }
    var shownVersion: String { catalogVersion ?? installedVersion ?? "" }

    var status: Status {
        guard let installed else { return .available }
        guard let catalogVersion else { return .installed }
        return IchibaModel.isNewer(catalogVersion, than: installed.manifest.version ?? "0") ? .update : .installed
    }

    var placesText: String {
        if isApp { return "Eigenes Fenster" }
        return places.map { $0 == "desktop" ? "Dock" : "Notch" }.joined(separator: " · ")
    }

    /// Short form for cards: "Musik", "Netzwerk", "Keine".
    var rightsText: String {
        var parts: [String] = []
        if permissions.contains("media") { parts.append("Musik") }
        if permissions.contains("system") { parts.append("Systemwerte") }
        if permissions.contains(where: { $0.hasPrefix("network:") }) { parts.append("Netzwerk") }
        return parts.isEmpty ? "Keine" : parts.joined(separator: ", ")
    }

    var manifestForRights: UkishimaWidgetManifest {
        UkishimaWidgetManifest(id: id, name: name, permissions: permissions, kind: isApp ? "app" : nil)
    }
}

@MainActor
final class IchibaModel: ObservableObject {
    static let baseURL = URL(string: "https://raw.githubusercontent.com/ukishima-app/widgets/main/")!

    enum LoadState: Equatable { case idle, loading, loaded, failed(String) }

    @Published var tab: IchibaTab = .widgets
    @Published var installedKind: IchibaInstalledKind = .widgets
    /// Set while the sidebar shows Ukishima's own widgets: "" for all, or one category.
    @Published var ukishimaCategory: String? = ""
    @Published var query = ""
    @Published var path: [String] = []
    @Published private(set) var catalog: [IchibaEntry] = []
    @Published private(set) var catalogApps: [IchibaEntry] = []
    @Published private(set) var state: LoadState = .idle
    @Published private(set) var busy: Set<String> = []
    @Published var pendingInstall: IchibaItem?
    @Published var pendingRemoval: IchibaItem?
    @Published var errorMessage: String?

    private let store = UkishimaWidgetStore.shared

    private static var cacheURL: URL {
        UkishimaWidgetStore.folder.deletingLastPathComponent()
            .appendingPathComponent("Ichiba", isDirectory: true)
            .appendingPathComponent("index.json")
    }

    nonisolated static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }

    // MARK: Loading

    func loadIfNeeded() async {
        guard state != .loading, state != .loaded else { return }
        await load()
    }

    func load() async {
        if catalog.isEmpty, let cached = try? Data(contentsOf: Self.cacheURL),
           let index = try? JSONDecoder().decode(IchibaIndex.self, from: cached) {
            apply(index)
        }
        state = .loading
        do {
            var request = URLRequest(url: Self.baseURL.appendingPathComponent("index.json"))
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UkishimaWidgetInstaller.InstallError(message: "Der Katalog antwortet nicht (Status \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
            }
            let index = try JSONDecoder().decode(IchibaIndex.self, from: data)
            apply(index)
            try? FileManager.default.createDirectory(at: Self.cacheURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? data.write(to: Self.cacheURL, options: .atomic)
            state = .loaded
        } catch is DecodingError {
            state = .failed("Der Katalog ist beschädigt.")
        } catch {
            state = .failed(error.localizedDescription)
        }
        store.reload()
    }

    /// Every entry in the apps list is an app, whatever it says itself.
    private func apply(_ index: IchibaIndex) {
        let blueprints = (index.blueprints ?? []).map { entry in
            var entry = entry
            entry.kind = "blueprint"
            return entry
        }
        catalog = (index.widgets.filter { $0.kind != "app" } + blueprints).filter { UkishimaVersion.fits($0.minAppVersion) }
        catalogApps = (index.apps ?? []).map { entry in
            var entry = entry
            entry.kind = "app"
            return entry
        }
    }

    // MARK: Items

    func items(for tab: IchibaTab) -> [IchibaItem] {
        var result: [IchibaItem] = []
        switch tab {
        case .apps:
            result = catalogApps.map { entry in item(entry: entry, installed: store.apps.first { $0.id == entry.id }) }
            // Apps installed from a file, which the catalog does not know.
            result += store.apps.filter { app in !catalogApps.contains { $0.id == app.id } }
                .map { item(entry: nil, installed: $0) }
        case .widgets:
            result = catalog.map { entry in item(entry: entry, installed: store.widgets.first { $0.id == entry.id }) }
        case .installed:
            result = installedKind == .widgets
                ? store.widgets.filter { $0.appID == nil }
                    .map { widget in item(entry: catalog.first { $0.id == widget.id }, installed: widget) }
                : store.apps.map { app in item(entry: catalogApps.first { $0.id == app.id }, installed: app) }
        }
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return result }
        return result.filter {
            $0.name.localizedCaseInsensitiveContains(needle)
                || ($0.description ?? "").localizedCaseInsensitiveContains(needle)
        }
    }

    func item(id: String) -> IchibaItem? {
        let widget = store.installed(id: id)
        let entry = catalog.first { $0.id == id } ?? catalogApps.first { $0.id == id }
        guard widget != nil || entry != nil else { return nil }
        return item(entry: entry, installed: widget)
    }

    private func item(entry: IchibaEntry?, installed: UkishimaWidget?) -> IchibaItem {
        let manifest = installed?.manifest
        return IchibaItem(
            id: entry?.id ?? manifest?.id ?? "",
            name: entry?.name ?? manifest?.name ?? "",
            publisher: entry?.publisher,
            description: entry?.description ?? manifest?.description,
            permissions: entry?.permissions ?? manifest?.permissions ?? [],
            places: entry?.places ?? manifest?.places ?? ["notch"],
            preview: entry?.preview ?? manifest?.preview ?? [],
            changes: entry?.changes ?? manifest?.changes,
            catalogVersion: entry?.version,
            installed: installed,
            entry: entry,
            isApp: entry?.kind == "app" || manifest?.isApp == true,
            screenshotURL: Self.screenshotURL(entry: entry, installed: installed))
    }

    private static func screenshotURL(entry: IchibaEntry?, installed: UkishimaWidget?) -> URL? {
        if let installed, let file = installed.manifest.screenshot {
            let url = installed.folder.appendingPathComponent(file).standardizedFileURL
            if url.path.hasPrefix(installed.folder.path + "/"), FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        guard let path = entry?.screenshot, let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              url.host == baseURL.host else { return nil }
        return url
    }

    // MARK: Actions

    /// New widgets and updates that ask for other rights are confirmed first.
    func requestInstall(_ item: IchibaItem) {
        if let installed = item.installed,
           Set(installed.manifest.permissions ?? []) == Set(item.permissions) {
            Task { await install(item) }
        } else {
            pendingInstall = item
        }
    }

    func install(_ item: IchibaItem) async {
        guard let entry = item.entry, !busy.contains(item.id) else { return }
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("ichiba-\(UUID().uuidString).jbwidget")
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            guard let url = URL(string: entry.package, relativeTo: Self.baseURL)?.absoluteURL,
                  url.host == Self.baseURL.host else {
                throw UkishimaWidgetInstaller.InstallError(message: "Die Paketadresse im Katalog ist ungültig.")
            }
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UkishimaWidgetInstaller.InstallError(message: "Das Paket konnte nicht geladen werden.")
            }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == entry.sha256.lowercased() else {
                throw UkishimaWidgetInstaller.InstallError(message: "Die Prüfsumme des Pakets stimmt nicht. Es wurde nicht installiert.")
            }
            try data.write(to: temp)
            // An open app gets its new version on the next start.
            let wasOpen = entry.kind == "app" && UkishimaWebAppWindows.shared.isOpen(entry.id)
            if wasOpen { UkishimaWebAppWindows.shared.close(id: entry.id) }
            try UkishimaWidgetInstaller.installFromCatalog(temp, expected: entry.manifest)
            if wasOpen { UkishimaWebAppWindows.shared.open(id: entry.id) }
        } catch {
            errorMessage = error.localizedDescription
        }
        objectWillChange.send()
    }

    func remove(_ item: IchibaItem) {
        guard let widget = item.installed else { return }
        do {
            try UkishimaWidgetInstaller.remove(widget)
            if tab == .installed, item.entry == nil { path.removeAll() }
        } catch {
            errorMessage = error.localizedDescription
        }
        objectWillChange.send()
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: UkishimaWidgetInstaller.fileExtension) ?? .zip]
        panel.allowsMultipleSelection = true
        panel.prompt = "Installieren"
        guard panel.runModal() == .OK else { return }
        UkishimaWidgetInstaller.install(panel.urls)
    }
}
