// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

enum IchibaStyle {
    /// Shu red from the app icon. White text on it reaches 5.4:1.
    static let accent = Color(red: 0.75294, green: 0.22353, blue: 0.16863)
    static let washi = Color(red: 0.98431, green: 0.96863, blue: 0.94118)
    static let cardRadius: CGFloat = 16
    static let buttonWidth: CGFloat = 136
}

struct IchibaView: View {
    /// Path entries for a dock widget's editor: "dock:clock", "dock:web.<id>".
    static let dockPrefix = "dock:"
    @ObservedObject var model: IchibaModel
    @ObservedObject private var store = UkishimaWidgetStore.shared

    var body: some View {
        NavigationSplitView {
            IchibaSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            NavigationStack(path: $model.path) {
                IchibaListView(model: model)
                    .navigationDestination(for: String.self) { id in
                        Group {
                            if id.hasPrefix(Self.dockPrefix) {
                                UkishimaIchibaWidgetEditor(id: String(id.dropFirst(Self.dockPrefix.count)))
                            } else {
                                IchibaDetailView(model: model, id: id)
                            }
                        }
                        .navigationBarBackButtonHidden(true)
                        .toolbar {
                            ToolbarItem(placement: .navigation) {
                                Button { if !model.path.isEmpty { model.path.removeLast() } } label: {
                                    Label("Zurück", systemImage: "chevron.left")
                                }
                                .keyboardShortcut("[", modifiers: .command)
                                .help("Zurück zur Übersicht")
                            }
                        }
                    }
            }
        }
        .searchable(text: $model.query, placement: .toolbar, prompt: "Widgets und Apps suchen")
        .alert("„\(model.pendingInstall?.name ?? "")“ installieren?",
               isPresented: Binding(get: { model.pendingInstall != nil },
                                    set: { if !$0 { model.pendingInstall = nil } }),
               presenting: model.pendingInstall) { item in
            Button(item.installed == nil ? "Installieren" : "Aktualisieren") {
                Task { await model.install(item) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { item in
            Text("\(item.subject) darf:\n" + UkishimaWidgetInstaller.permissionLines(for: item.manifestForRights)
                .map { "• \($0)" }.joined(separator: "\n"))
        }
        .confirmationDialog("„\(model.pendingRemoval?.name ?? "")“ deinstallieren?",
                            isPresented: Binding(get: { model.pendingRemoval != nil },
                                                 set: { if !$0 { model.pendingRemoval = nil } }),
                            presenting: model.pendingRemoval) { item in
            Button("Deinstallieren", role: .destructive) { model.remove(item) }
            Button("Abbrechen", role: .cancel) {}
        } message: { item in
            Text("\(item.subject) und \(item.isApp ? "ihre" : "seine") Daten werden gelöscht.")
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

    private let columns = [GridItem(.adaptive(minimum: 340, maximum: 460), spacing: 20, alignment: .top)]

    var body: some View {
        let items = model.items(for: model.tab)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let category = model.ukishimaCategory {
                    UkishimaWidgetGallery(display: UkishimaDockScreens.mainID,
                                          edit: { model.path.append(IchibaView.dockPrefix + $0) },
                                          query: model.query, includesWeb: false,
                                          category: category, showsEdit: false)
                    // Widgets from the online catalog join the full list, after Ukishima's own.
                    let more = model.items(for: .widgets).filter { $0.installed == nil }
                    if category.isEmpty, !more.isEmpty {
                        Text("Aus dem Katalog").font(.title2.weight(.semibold)).padding(.top, 8)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                            ForEach(more) { item in IchibaCard(model: model, item: item) }
                        }
                    }
                } else {
                if model.tab != .installed, case .failed(let reason) = model.state {
                    IchibaNotice(text: "Der Katalog ist gerade nicht erreichbar. \(reason)",
                                 action: "Erneut versuchen") { Task { await model.load() } }
                }
                if model.tab == .installed {
                    // Widgets and apps apart, chosen at the top.
                    Picker("Installiert", selection: $model.installedKind) {
                        ForEach(IchibaInstalledKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 280)
                    if model.installedKind == .widgets, hasDockWidgets {
                        Text("Im Dock").font(.title2.weight(.semibold))
                        UkishimaWidgetGallery(display: UkishimaDockScreens.mainID,
                                              edit: { model.path.append(IchibaView.dockPrefix + $0) },
                                              query: model.query, includesWeb: false, usedOnly: true, includesApps: false,
                                              showsEdit: false)
                        if !items.isEmpty { Text("Aus dem Katalog").font(.title2.weight(.semibold)).padding(.top, 8) }
                    }
                }
                if items.isEmpty {
                    if !(model.tab == .installed && model.installedKind == .widgets && hasDockWidgets) { emptyState }
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(items) { item in
                            IchibaCard(model: model, item: item)
                        }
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

    /// Ukishima's own widgets in a dock; app mini widgets count with their apps.
    private var hasDockWidgets: Bool {
        UkishimaWidgetCatalog.usedIDs.contains { !($0.hasPrefix("web.") && $0.hasSuffix(".mini")) }
    }

    private var header: some View {
        // Text left, drawing right, side by side: nothing sits on top of the lines.
        // The drawing gives way first when the window gets narrow.
        HStack(alignment: .bottom, spacing: 32) {
            headerText
                .layoutPriority(1)
            Spacer(minLength: 0)
            UkishimaIchibaBanner()
        }
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.largeTitle.weight(.bold))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460, alignment: .leading)
            // Installing from a file belongs where new things come from, not to what is installed.
            if (model.ukishimaCategory ?? "") == "", model.ukishimaCategory != nil || model.tab != .installed {
                Button("Datei installieren …") { model.chooseFile() }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                    .padding(.top, 12)
            }
        }
        .frame(minWidth: 280, alignment: .leading)
    }

    private var title: String {
        guard let category = model.ukishimaCategory else { return model.tab == .widgets ? "Katalog" : model.tab.title }
        return category.isEmpty ? "Alle Widgets" : category
    }

    private var subtitle: String {
        if model.ukishimaCategory != nil {
            return "Alle Widgets für das Dock. Anpassen kannst du sie in den Einstellungen unter Ukishima-Dock."
        }
        switch model.tab {
        case .widgets: return "Für die Notch und das Dock. Vor jeder Installation siehst du, was ein Widget darf."
        case .apps: return "Kleine Web-Apps, die in einem eigenen Fenster laufen. Vor jeder Installation siehst du, was eine App darf."
        case .installed: return "Die Widgets in deinen Docks und alles, was du aus dem Katalog geladen hast."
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
                    if model.state == .loading {
                        ProgressView("Katalog wird geladen …")
                    } else {
                        ContentUnavailableView("Noch keine Apps", systemImage: "macwindow",
                                               description: Text("Sobald es Apps für Ukishima gibt, erscheinen sie hier."))
                    }
                case .installed where model.installedKind == .apps:
                    ContentUnavailableView {
                        Label("Noch keine Apps installiert", systemImage: "macwindow")
                    } description: {
                        Text("Apps findest du links unter Erweiterungen.")
                    } actions: {
                        Button("Zu den Apps") { model.tab = .apps; model.path.removeAll() }
                            .buttonStyle(IchibaPillStyle(kind: .primary, width: nil))
                    }
                case .installed:
                    ContentUnavailableView {
                        Label("Noch nichts installiert", systemImage: "tray")
                    } description: {
                        Text("Widgets lädst du im Katalog.")
                    } actions: {
                        Button("Zum Katalog") { model.ukishimaCategory = ""; model.path.removeAll() }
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
        .contextMenu {
            if let app = item.installed, item.isApp {
                Button("Öffnen") { UkishimaWebAppWindows.shared.open(app) }
            }
            Button("Details") { model.path.append(item.id) }
            if item.installed != nil {
                Divider()
                Button("Deinstallieren …", role: .destructive) { model.pendingRemoval = item }
            }
        }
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
        if let url = item.screenshotURL {
            IchibaScreenshot(url: url, radius: large ? IchibaStyle.cardRadius : 12)
                .accessibilityHidden(true)
        } else {
            lines
        }
    }

    private var lines: some View {
        let lines = item.preview
        return VStack(alignment: .leading, spacing: large ? 8 : 4) {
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

/// An app's picture, filling its frame. Local files load at once; the catalog's
/// come over the network, with the light surface of the pictures while they load.
private struct IchibaScreenshot: View {
    let url: URL
    let radius: CGFloat
    private static let surface = Color(red: 0.957, green: 0.933, blue: 0.890)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // The frame takes the card's size; the picture lies on it and never widens it.
        Self.surface
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if url.isFileURL, let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.separator))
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
            Button { model.requestInstall(item) } label: { label("Installieren", busy: busy) }
                .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
                .disabled(busy || item.entry == nil)
        case .update:
            Button { model.requestInstall(item) } label: { label("Aktualisieren", busy: busy) }
                .buttonStyle(IchibaPillStyle(kind: .accent, width: IchibaStyle.buttonWidth))
                .disabled(busy)
        case .installed where item.isApp && model.tab == .apps:
            // In the apps list opening comes first; under "Installiert" the card uninstalls, as for widgets.
            Button("Öffnen") { if let app = item.installed { UkishimaWebAppWindows.shared.open(app) } }
                .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
                .disabled(busy)
        case .installed where item.isApp:
            HStack(spacing: 8) {
                Button("Öffnen") { if let app = item.installed { UkishimaWebAppWindows.shared.open(app) } }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
                Button("Deinstallieren") { model.pendingRemoval = item }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
            }
            .disabled(busy)
        case .installed:
            // Installed: removable right here; the alert asks first.
            Button("Deinstallieren") { model.pendingRemoval = item }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
                .disabled(busy)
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
    @ObservedObject private var dockSettings = UkishimaDockSettings.shared
    let id: String

    var body: some View {
        Group {
            if let item = model.item(id: id) {
                content(item)
            } else {
                ContentUnavailableView("Nicht mehr vorhanden", systemImage: "questionmark.square.dashed",
                                       description: Text("Das ist weder installiert noch im Katalog."))
            }
        }
        .navigationTitle(model.item(id: id)?.name ?? "Ichiba")
    }

    private func content(_ item: IchibaItem) -> some View {
        // Picture beside the text while both fit; in a narrow window one below the other.
        ScrollView {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 40) {
                    picture(item).frame(width: 440)
                    info(item).frame(minWidth: 420, maxWidth: 640, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 24) {
                    info(item)
                    picture(item).frame(maxWidth: 640)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func picture(_ item: IchibaItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            IchibaPreview(item: item, large: true)
                .frame(height: 300)
            Text("Läuft in: \(item.placesText)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func info(_ item: IchibaItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.largeTitle.weight(.bold))
                Text(versionLine(item))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Side by side while they fit, else one below the other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(item) }
                VStack(alignment: .leading, spacing: 8) { actions(item) }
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
                if item.installed != nil, item.entry != nil {
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Text("Updates").fontWeight(.semibold)
                            .frame(width: 160, alignment: .leading)
                        IchibaAutoUpdateToggle(id: item.id)
                    }
                }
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
    }

    /// The page's buttons, each with its full label.
    @ViewBuilder
    private func actions(_ item: IchibaItem) -> some View {
        if let app = item.installed, item.isApp {
            if item.status == .installed {
                Button("Öffnen") { UkishimaWebAppWindows.shared.open(app) }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
            }
            if app.manifest.widget != nil {
                let docked = UkishimaWebAppWindows.shared.isInDock(app.id)
                Button(docked ? "Aus dem Dock nehmen" : "Ins Dock legen") {
                    if docked { UkishimaWebAppWindows.shared.removeFromDock(app.id) }
                    else { UkishimaWebAppWindows.shared.addToDock(app.id) }
                }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                .fixedSize()
            }
            Button("Deinstallieren") { model.pendingRemoval = item }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
        } else if let widget = item.installed {
            Button("Im Dock anpassen") { UkishimaDockEditor.shared.customize("web.\(widget.id)", on: UkishimaDockScreens.mainID) }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                .fixedSize()
            Button("Deinstallieren") { model.pendingRemoval = item }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
        }
        if item.status != .installed {
            IchibaActionButton(model: model, item: item)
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

/// Leaves one widget or app out of the automatic updates, or takes it back in.
private struct IchibaAutoUpdateToggle: View {
    let id: String
    @State private var on: Bool
    @AppStorage(IchibaAutoUpdate.key, store: UkishimaDockSettings.defaults) private var allOn = true

    init(id: String) {
        self.id = id
        _on = State(initialValue: IchibaAutoUpdate.isOn(for: id))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Automatisch aktualisieren", isOn: $on)
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!allOn)
                .onChange(of: on) { _, value in IchibaAutoUpdate.setOn(value, for: id) }
            if !allOn {
                Text("Automatische Updates sind in den Dock-Einstellungen unter Ichiba ausgeschaltet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Dock widget editor

/// A dock widget's editor as a page in Ichiba.
private struct UkishimaIchibaWidgetEditor: View {
    let id: String

    var body: some View {
        ScrollView {
            UkishimaWidgetEditor(id: id, display: UkishimaDockScreens.mainID)
                .frame(maxWidth: 620, alignment: .leading)
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(UkishimaWidgetCatalog.title(id))
    }
}

// MARK: - Sidebar

/// Where Ichiba can show: Ukishima's own widgets by category, the catalog,
/// apps and what is installed.
private struct IchibaSidebar: View {
    @ObservedObject var model: IchibaModel

    private enum Place: Hashable {
        case ukishima(String)
        case tab(IchibaTab)
    }

    private static let categoryIcons: [String: String] = [
        "Uhr": "clock", "Kalender": "calendar", "Wetter": "cloud.sun", "Musik": "music.note", "Fokus": "timer", "System": "cpu", "Gestaltung": "rectangle.split.3x1", "Apps": "macwindow",
    ]

    var body: some View {
        List(selection: selection) {
            Section("Katalog") {
                Label("Alle Widgets", systemImage: "square.grid.2x2").tag(Place.ukishima(""))
                ForEach(UkishimaWidgetCatalog.categories(includesWeb: false),
                        id: \.self) { category in
                    Label(category, systemImage: Self.categoryIcons[category] ?? "square").tag(Place.ukishima(category))
                }
            }
            Section("Erweiterungen") {
                Label("Apps", systemImage: "puzzlepiece.extension").tag(Place.tab(.apps))
            }
            Section("Auf diesem Mac") {
                Label("Installiert", systemImage: "tray.full").tag(Place.tab(.installed))
            }
        }
        .listStyle(.sidebar)
        // A second click on the chosen entry changes no selection; it still leads back to the overview.
        .simultaneousGesture(TapGesture().onEnded { model.path.removeAll() })
    }

    private var selection: Binding<Place?> {
        Binding(get: {
            if let category = model.ukishimaCategory { return .ukishima(category) }
            return .tab(model.tab)
        }, set: { place in
            guard let place else { return }
            model.path.removeAll()
            switch place {
            case .ukishima(let category):
                model.ukishimaCategory = category
            case .tab(let tab):
                model.ukishimaCategory = nil
                model.tab = tab
            }
        })
    }
}
