// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

enum IchibaStyle {
    /// Shu red from the app icon. White text on it reaches 5.4:1.
    static let accent = Color(red: 0.75294, green: 0.22353, blue: 0.16863)
    static let washi = Color(red: 0.98431, green: 0.96863, blue: 0.94118)
    static let cardRadius: CGFloat = 16
    static let buttonWidth: CGFloat = 112
}

struct IchibaView: View {
    @ObservedObject var model: IchibaModel
    @ObservedObject private var store = UkishimaWidgetStore.shared

    var body: some View {
        NavigationStack(path: $model.path) {
            IchibaListView(model: model)
                .navigationDestination(for: String.self) { id in
                    IchibaDetailView(model: model, id: id)
                }
        }
        .searchable(text: $model.query, placement: .toolbar, prompt: "Widgets und Apps suchen")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Bereich", selection: Binding(get: { model.tab },
                                                      set: { model.tab = $0; model.path.removeAll() })) {
                    ForEach(IchibaTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        .alert("„\(model.pendingInstall?.name ?? "")“ installieren?",
               isPresented: Binding(get: { model.pendingInstall != nil },
                                    set: { if !$0 { model.pendingInstall = nil } }),
               presenting: model.pendingInstall) { item in
            Button(item.installed == nil ? "Installieren" : "Aktualisieren") {
                Task { await model.install(item) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { item in
            Text("Das Widget darf:\n" + UkishimaWidgetInstaller.permissionLines(for: item.manifestForRights)
                .map { "• \($0)" }.joined(separator: "\n"))
        }
        .confirmationDialog("„\(model.pendingRemoval?.name ?? "")“ entfernen?",
                            isPresented: Binding(get: { model.pendingRemoval != nil },
                                                 set: { if !$0 { model.pendingRemoval = nil } }),
                            presenting: model.pendingRemoval) { item in
            Button("Entfernen", role: .destructive) { model.remove(item) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Das Widget und seine Einstellungen werden gelöscht.")
        }
        .alert("Das hat nicht geklappt",
               isPresented: Binding(get: { model.errorMessage != nil },
                                    set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

// MARK: - Overview

private struct IchibaListView: View {
    @ObservedObject var model: IchibaModel
    @ObservedObject private var store = UkishimaWidgetStore.shared

    private let columns = [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: 20, alignment: .top)]

    var body: some View {
        let items = model.items(for: model.tab)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if model.tab == .widgets, case .failed(let reason) = model.state {
                    IchibaNotice(text: "Der Katalog ist gerade nicht erreichbar. \(reason)",
                                 action: "Erneut versuchen") { Task { await model.load() } }
                }
                if items.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(items) { item in
                            IchibaCard(model: model, item: item)
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Ichiba 市場")
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.tab.title)
                    .font(.largeTitle.weight(.bold))
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.tab != .apps {
                Button("Datei installieren …") { model.chooseFile() }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
            }
        }
    }

    private var subtitle: String {
        switch model.tab {
        case .widgets: return "Für die Notch und die Desktop-Leiste. Vor jeder Installation siehst du, was ein Widget darf."
        case .apps: return "Erweiterungen, die mehr können als ein Widget."
        case .installed: return "Alles, was gerade in Ukishima installiert ist."
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        Group {
            if !model.query.isEmpty {
                ContentUnavailableView.search(text: model.query)
            } else {
                switch model.tab {
                case .widgets:
                    if model.state == .loading {
                        ProgressView("Katalog wird geladen …")
                    } else {
                        ContentUnavailableView("Keine Widgets im Katalog", systemImage: "square.grid.2x2")
                    }
                case .apps:
                    ContentUnavailableView("Noch keine Apps", systemImage: "puzzlepiece.extension",
                                           description: Text("Sobald es Apps für Ukishima gibt, erscheinen sie hier."))
                case .installed:
                    ContentUnavailableView {
                        Label("Noch nichts installiert", systemImage: "tray")
                    } description: {
                        Text("Widgets lädst du im Bereich Widgets.")
                    } actions: {
                        Button("Zu den Widgets") { model.tab = .widgets; model.path.removeAll() }
                            .buttonStyle(IchibaPillStyle(kind: .primary, width: nil))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 320)
    }
}

private struct IchibaNotice: View {
    let text: String
    let action: String
    let perform: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button(action, action: perform)
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }
}

private struct IchibaCard: View {
    @ObservedObject var model: IchibaModel
    let item: IchibaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            IchibaPreview(item: item, large: false)
                .frame(height: 148)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name)
                        .font(.headline)
                    Text(item.shownVersion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(item.description ?? "")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.horizontal, 4)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.placesText)
                        .fontWeight(.medium)
                    Text("Rechte: \(item.rightsText)")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .lineLimit(1)
                Spacer(minLength: 0)
                IchibaActionButton(model: model, item: item)
            }
            .padding([.horizontal, .bottom], 4)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: IchibaStyle.cardRadius).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: IchibaStyle.cardRadius).strokeBorder(.separator))
        .contentShape(RoundedRectangle(cornerRadius: IchibaStyle.cardRadius))
        .onTapGesture { model.path.append(item.id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Details") { model.path.append(item.id) }
    }
}

/// The three sample lines on black, like the widget in the notch.
private struct IchibaPreview: View {
    let item: IchibaItem
    let large: Bool

    var body: some View {
        let lines = item.preview
        VStack(alignment: .leading, spacing: large ? 8 : 4) {
            if lines.count >= 3 {
                Text(lines[0])
                    .font(.system(size: large ? 16 : 12))
                    .foregroundStyle(.white.opacity(0.72))
                Text(lines[1])
                    .font(.system(size: large ? 72 : 36, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(lines[2])
                    .font(.system(size: large ? 16 : 12))
                    .foregroundStyle(.white.opacity(0.72))
            } else {
                Text(item.name)
                    .font(.system(size: large ? 40 : 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, large ? 36 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: large ? IchibaStyle.cardRadius : 12).fill(Color(white: 0.067)))
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// Every Ichiba button: a capsule of one height, with a short press.
struct IchibaPillStyle: ButtonStyle {
    enum Kind { case primary, accent, neutral }
    let kind: Kind
    let width: CGFloat?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(width: width, height: 30)
            .background(Capsule().fill(background))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }

    private var background: Color {
        switch kind {
        case .primary: return .primary
        case .accent: return IchibaStyle.accent
        case .neutral: return Color.secondary.opacity(0.16)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Color(nsColor: .windowBackgroundColor)
        case .accent: return IchibaStyle.washi
        case .neutral: return .primary
        }
    }
}

private struct IchibaActionButton: View {
    @ObservedObject var model: IchibaModel
    let item: IchibaItem

    var body: some View {
        let busy = model.busy.contains(item.id)
        switch item.status {
        case .available:
            Button { model.requestInstall(item) } label: { label("Laden", busy: busy) }
                .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
                .disabled(busy || item.entry == nil)
        case .update:
            Button { model.requestInstall(item) } label: { label("Aktualisieren", busy: busy) }
                .buttonStyle(IchibaPillStyle(kind: .accent, width: IchibaStyle.buttonWidth))
                .disabled(busy)
        case .installed:
            Button("Installiert") {}
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
                .allowsHitTesting(false)
                .accessibilityLabel("Installiert")
        }
    }

    @ViewBuilder
    private func label(_ title: String, busy: Bool) -> some View {
        if busy {
            ProgressView().controlSize(.small)
        } else {
            Text(title)
        }
    }
}

// MARK: - Detail

private struct IchibaDetailView: View {
    @ObservedObject var model: IchibaModel
    @ObservedObject private var store = UkishimaWidgetStore.shared
    let id: String

    var body: some View {
        Group {
            if let item = model.item(id: id) {
                content(item)
            } else {
                ContentUnavailableView("Nicht mehr vorhanden", systemImage: "questionmark.square.dashed",
                                       description: Text("Dieses Widget ist weder installiert noch im Katalog."))
            }
        }
        .navigationTitle(model.item(id: id)?.name ?? "Ichiba")
    }

    private func content(_ item: IchibaItem) -> some View {
        ScrollView {
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 8) {
                    IchibaPreview(item: item, large: true)
                        .frame(height: 300)
                    Text("Läuft in: \(item.placesText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 480)

                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name)
                                .font(.largeTitle.weight(.bold))
                            Text(versionLine(item))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 8) {
                            if item.installed != nil {
                                Button("Entfernen") { model.pendingRemoval = item }
                                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: 128))
                            }
                            if item.status != .installed {
                                IchibaActionButton(model: model, item: item)
                            }
                        }
                    }
                    if let description = item.description {
                        Text(description)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 560, alignment: .leading)
                    }
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 14) {
                        Divider().gridCellUnsizedAxes(.horizontal)
                        row("Darf", UkishimaWidgetInstaller.permissionLines(for: item.manifestForRights)
                            .joined(separator: ", "))
                        Divider().gridCellUnsizedAxes(.horizontal)
                        row("Läuft in", item.placesText)
                        if let changes = item.changes, item.status == .update || item.installed == nil {
                            Divider().gridCellUnsizedAxes(.horizontal)
                            row("Neu in \(item.shownVersion)", changes)
                        }
                        if let widget = item.installed, let settings = widget.manifest.settings {
                            ForEach(settings) { setting in
                                Divider().gridCellUnsizedAxes(.horizontal)
                                GridRow {
                                    Text(setting.label).fontWeight(.semibold)
                                        .frame(width: 160, alignment: .leading)
                                    UkishimaWidgetSettingField(widget: widget, setting: setting)
                                }
                            }
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                    }
                    .font(.callout)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(32)
        }
    }

    private func row(_ title: String, _ text: String) -> some View {
        GridRow {
            Text(title).fontWeight(.semibold)
                .frame(width: 160, alignment: .leading)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func versionLine(_ item: IchibaItem) -> String {
        let publisher = item.publisher.map { "\($0) · " } ?? ""
        switch item.status {
        case .update:
            return publisher + "Version \(item.installedVersion ?? "?") installiert, \(item.shownVersion) verfügbar"
        case .installed:
            return publisher + "Version \(item.installedVersion ?? "?") installiert"
        case .available:
            return publisher + "Version \(item.shownVersion)"
        }
    }
}
