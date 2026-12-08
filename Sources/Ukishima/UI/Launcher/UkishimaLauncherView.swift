// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Files whose name matches the search, from Spotlight, in the home folder.
@MainActor
final class UkishimaLauncherFileSearch: ObservableObject {
    @Published private(set) var results: [URL] = []
    private let query = NSMetadataQuery()
    private var observer: NSObjectProtocol?

    init() {
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering,
                                                          object: query, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.collect() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func search(_ text: String) {
        query.stop()
        let term = text.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2, UkishimaCalculator.evaluate(term) == nil else { results = []; return }
        query.predicate = NSPredicate(format: "%K CONTAINS[cd] %@ AND %K != 'com.apple.application-bundle'",
                                      NSMetadataItemFSNameKey, term, NSMetadataItemContentTypeKey)
        query.start()
    }

    private func collect() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        let count = min(query.resultCount, 6)
        results = (0..<count).compactMap { index in
            (query.result(at: index) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String
        }.map { URL(fileURLWithPath: $0) }
        query.stop()
    }
}

struct UkishimaLauncherView: View {
    let items: [UkishimaLauncherItem]
    let onClose: () -> Void
    @StateObject private var files = UkishimaLauncherFileSearch()
    @ObservedObject private var dock = UkishimaDockSettings.shared

    @State private var query = ""
    @State private var selection = 0
    @State private var folder: UkishimaLauncherItem?
    @FocusState private var searchFocused: Bool

    private static let columns = 7
    private static let icon: CGFloat = 80

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// What the grid shows: a folder's apps, the search hits, or everything.
    private var shown: [UkishimaLauncherItem] {
        if let folder { return folder.children }
        guard searching else { return items }
        let needle = query.trimmingCharacters(in: .whitespaces)
        let hits = UkishimaLauncherCatalog.allApps(items).filter { $0.name.localizedCaseInsensitiveContains(needle) }
        return hits.sorted { lhs, rhs in
            let left = lhs.name.lowercased().hasPrefix(needle.lowercased())
            let right = rhs.name.lowercased().hasPrefix(needle.lowercased())
            return left != right ? left : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private var result: Double? { searching ? UkishimaCalculator.evaluate(query) : nil }

    var body: some View {
        ZStack {
            Color(red: 0.047, green: 0.055, blue: 0.063).opacity(0.82)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { if folder == nil { onClose() } else { folder = nil } }
                .accessibilityHidden(true)
            VStack(spacing: 32) {
                searchField
                if let result { calculator(result) }
                if let folder {
                    HStack(spacing: 12) {
                        Button { self.folder = nil; selection = 0 } label: {
                            Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Zurück")
                        .accessibilityLabel("Zurück")
                        Text(folder.name).font(.system(size: 22, weight: .semibold))
                    }
                }
                grid
            }
            .padding(.top, 72)
            .padding(.bottom, 40)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onAppear { searchFocused = true }
        .onChange(of: query) {
            selection = 0
            folder = nil
            files.search(query)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.75))
            TextField("Apps suchen oder rechnen", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .focused($searchFocused)
                .onSubmit(openSelection)
                .onKeyPress(.escape) {
                    if folder != nil { folder = nil } else if searching { query = "" } else { onClose() }
                    return .handled
                }
                .onKeyPress(.leftArrow) { move(-1) }
                .onKeyPress(.rightArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-Self.columns) }
                .onKeyPress(.downArrow) { move(Self.columns) }
        }
        .padding(.horizontal, 18)
        .frame(width: 520, height: 46)
        .background(Capsule().fill(Color.white.opacity(0.14)))
    }

    private func calculator(_ value: Double) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rechner").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                Text("= " + UkishimaCalculator.format(value)).font(.system(size: 28, weight: .semibold)).monospacedDigit()
                    .textSelection(.enabled)
            }
            Spacer()
            Button("Kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(UkishimaCalculator.format(value), forType: .string)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal, 16)
        .frame(width: 520, height: 72)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.12)))
    }

    private var grid: some View {
        let entries = shown
        return ScrollView {
            VStack(spacing: 32) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(110), spacing: 48), count: Self.columns), spacing: 32) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, item in
                        tile(item, selected: index == selection)
                    }
                }
                if searching, folder == nil, !files.results.isEmpty { fileList }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .overlay {
            if entries.isEmpty, result == nil, files.results.isEmpty {
                Text("Keine App gefunden").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Dateien").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 12)
            ForEach(files.results, id: \.self) { url in
                Button {
                    NSWorkspace.shared.open(url)
                    onClose()
                } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(url.lastPathComponent).font(.system(size: 14, weight: .semibold))
                            Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                        }
                        .lineLimit(1)
                        .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(UkishimaLauncherPressStyle())
                .contextMenu {
                    Button("Im Finder zeigen") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                        onClose()
                    }
                }
            }
        }
        .frame(width: 560)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.08)))
    }

    private func tile(_ item: UkishimaLauncherItem, selected: Bool) -> some View {
        Button { open(item) } label: {
            VStack(spacing: 8) {
                Group {
                    if item.isFolder {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(18), spacing: 5), count: 3), spacing: 5) {
                            ForEach(item.children.prefix(9)) { child in
                                Image(nsImage: NSWorkspace.shared.icon(forFile: child.url.path)).resizable()
                                    .frame(width: 18, height: 18)
                            }
                        }
                        .frame(width: Self.icon, height: Self.icon)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.14)))
                    } else {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable()
                            .frame(width: Self.icon, height: Self.icon)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white, lineWidth: selected ? 3 : 0)
                        .padding(-4)
                }
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .frame(maxWidth: 110)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(UkishimaLauncherPressStyle())
        .help(item.name)
        .accessibilityLabel(item.isFolder ? "Ordner \(item.name)" : item.name)
        .contextMenu {
            if !item.isFolder, let id = UkishimaDockSettings.bundleID(ofAppAt: item.url) {
                Button(dock.pinned.contains(id) ? "Aus dem Dock entfernen" : "Im Dock behalten") {
                    dock.togglePin(id)
                }
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            }
        }
    }

    private func move(_ offset: Int) -> KeyPress.Result {
        let count = shown.count
        guard count > 0 else { return .ignored }
        selection = min(max(0, selection + offset), count - 1)
        return .handled
    }

    private func openSelection() {
        if let result, shown.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(UkishimaCalculator.format(result), forType: .string)
            return
        }
        let entries = shown
        guard entries.indices.contains(selection) else { return }
        open(entries[selection])
    }

    private func open(_ item: UkishimaLauncherItem) {
        if item.isFolder {
            folder = item
            selection = 0
            return
        }
        NSWorkspace.shared.openApplication(at: item.url, configuration: NSWorkspace.OpenConfiguration())
        onClose()
    }
}

private struct UkishimaLauncherPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
