// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

// MARK: - Choice cards

/// A choice drawn as a small picture with its name under it, in the look of
/// the picture choices on the other settings pages.
struct UkishimaChoiceCard<Picture: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                picture.frame(height: 46)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? Color.accentColor : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(selected ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.55) : .clear, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private func pictureFill(_ selected: Bool) -> Color { selected ? .accentColor.opacity(0.35) : .secondary.opacity(0.3) }
private func pictureMark(_ selected: Bool) -> Color { selected ? .accentColor : .secondary.opacity(0.65) }

/// A display in its proportions, with its dock at its edge.
struct UkishimaScreenPicture: View {
    let aspect: CGFloat
    let look: UkishimaDockDisplay
    let selected: Bool

    var body: some View {
        let height: CGFloat = 40
        let width = min(96, max(40, height * aspect))
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(pictureFill(selected))
            .overlay(alignment: alignment) {
                if look.shown { bar.padding(3) }
            }
            .frame(width: width, height: height)
    }

    private var alignment: Alignment {
        switch look.edge {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private var bar: some View {
        Capsule().fill(pictureMark(selected))
            .frame(width: look.edge.isVertical ? 4 : 28, height: look.edge.isVertical ? 22 : 4)
    }
}

/// A screen with the dock at one edge.
struct UkishimaEdgePicture: View {
    let edge: UkishimaDockEdge
    let selected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(pictureFill(selected))
            .overlay(alignment: edge == .bottom ? .bottom : edge == .left ? .leading : .trailing) {
                Capsule().fill(pictureMark(selected))
                    .frame(width: edge.isVertical ? 5 : 36, height: edge.isVertical ? 26 : 5)
                    .padding(4)
            }
            .frame(width: 66, height: 42)
    }
}

/// A dock strip with app icons, widgets or both.
struct UkishimaContentPicture: View {
    let content: UkishimaDockContent
    let selected: Bool

    var body: some View {
        HStack(spacing: 3) {
            if content != .widgets {
                ForEach(0..<(content == .apps ? 4 : 2), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(pictureMark(selected))
                        .frame(width: 10, height: 10)
                }
            }
            if content == .mixed {
                Capsule().fill(pictureMark(selected).opacity(0.5)).frame(width: 1.5, height: 10)
            }
            if content != .apps {
                ForEach(0..<(content == .widgets ? 2 : 1), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(pictureMark(selected))
                        .frame(width: 22, height: 10)
                }
            }
        }
        .padding(4)
        .background(pictureFill(selected), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .frame(height: 42)
    }
}

/// A dock strip as tall as the size it stands for.
struct UkishimaSizePicture: View {
    let icon: CGFloat
    let selected: Bool

    var body: some View {
        let side = (icon / UkishimaDockSize.xxlarge.icon * 22).rounded()
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: side * 0.25, style: .continuous).fill(pictureMark(selected))
                    .frame(width: side, height: side)
            }
        }
        .padding(side * 0.18)
        .background(pictureFill(selected), in: RoundedRectangle(cornerRadius: side * 0.4, style: .continuous))
        .frame(height: 42, alignment: .bottom)
    }
}

/// The dock over a colourful desktop, at the chosen opacity and glass.
struct UkishimaBackgroundPreview: View {
    let look: UkishimaDockDisplay

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.98, green: 0.62, blue: 0.36), Color(red: 0.55, green: 0.33, blue: 0.85),
                                    Color(red: 0.16, green: 0.42, blue: 0.86)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // Shapes behind the bar, so its blur and opacity can be seen.
            HStack(spacing: 18) {
                Circle().fill(.white.opacity(0.85)).frame(width: 44)
                RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.5)).frame(width: 90, height: 30)
                Circle().fill(Color(red: 1, green: 0.85, blue: 0.3)).frame(width: 30)
            }
            .offset(y: -18)
            HStack(spacing: 6) {
                ForEach([Color.blue, .green, .orange], id: \.self) { color in
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color.gradient).frame(width: 28, height: 28)
                }
                Capsule().fill(.white.opacity(0.3)).frame(width: 1.5, height: 22)
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DockMetrics.tile)
                    .frame(width: 64, height: 28)
                    .overlay(Text("9:41").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white))
            }
            .padding(5)
            .background { UkishimaDockPreviewBar(look: look) }
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            .padding(.bottom, 10)
        }
        .frame(height: 110)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The bar of the preview. A real blur of the preview's own desktop is not
/// possible inside a window, so the glass is drawn with SwiftUI's material.
private struct UkishimaDockPreviewBar: View {
    let look: UkishimaDockDisplay

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if look.usesGlass {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.black.opacity(look.opacity * 0.5))
                shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.16), location: 0),
                                                  .init(color: .white.opacity(0.04), location: 0.45),
                                                  .init(color: .clear, location: 1)],
                                          startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.08)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .environment(\.colorScheme, .dark)
        } else {
            shape.fill(Color.black.opacity(look.opacity)).overlay(shape.strokeBorder(.white.opacity(0.1)))
        }
    }
}

// MARK: - Widget catalog

/// Every widget the dock can show: Ukishima's own and the web widgets installed from Ichiba.
@MainActor
enum UkishimaWidgetCatalog {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let category: String
        let description: String
        var isWeb: Bool { id.hasPrefix("web.") }
        /// An app's mini widget. It counts with Ukishima's own, so Ichiba lists it too.
        var isApp: Bool { isWeb && id.hasSuffix(".mini") }
        /// A blueprint from Ichiba: it takes the place of Ukishima's own clocks and weather widgets.
        var isBlueprint: Bool { UkishimaBlueprints.widget(for: id) != nil }
        var listed: Bool { !isWeb || isApp || isBlueprint }
    }

    /// Every widget in a dock of the connected displays, by its gallery id.
    static var usedIDs: Set<String> {
        let settings = UkishimaDockSettings.shared
        return Set(NSScreen.screens.flatMap { settings.display(of: $0).widgets }.map { id in
            let base = UkishimaWidgetID.base(id)
            return base.hasPrefix("divider.") ? "divider" : base.hasPrefix("spacer.") ? "spacer" : base
        })
    }

    /// Installed widgets without a category in their manifest: by their id, else "Weitere".
    private static let knownCategories = ["de.jblab.widgets.uhr": "Uhr", "de.jblab.widgets.wetter": "Wetter"]

    static func category(of widget: UkishimaWidget) -> String {
        widget.manifest.category ?? knownCategories[widget.id] ?? "Weitere"
    }

    static var entries: [Entry] {
        UkishimaDockSettings.builtInWidgets.map {
            Entry(id: $0.id, title: $0.title, category: $0.category,
                  description: UkishimaBuiltInWidgets.descriptions[$0.id] ?? "")
        } + UkishimaWidgetStore.shared.widgets.map {
            Entry(id: "web.\($0.id)", title: $0.manifest.name, category: category(of: $0),
                  description: $0.manifest.description ?? "")
        }
    }

    /// Categories in the order the widgets bring them; with `includesWeb` off, only those of Ukishima's own.
    static func categories(includesWeb: Bool = true) -> [String] {
        var seen: [String] = []
        for entry in entries where (includesWeb || entry.listed) && !seen.contains(entry.category) { seen.append(entry.category) }
        return seen
    }

    static func title(_ id: String) -> String {
        let id = UkishimaWidgetID.base(id)
        let base = id.hasPrefix("divider.") ? "divider" : id.hasPrefix("spacer.") ? "spacer" : id
        return entries.first { $0.id == base }?.title ?? id
    }

    /// Widgets whose size the dock fixes: rings and the round clock.
    static func hasWidth(_ id: String) -> Bool { let id = UkishimaWidgetID.base(id); return !["analogclock", "analogclock.modern", "analogclock.classic", "cpu", "ram", "battery", "date", "music.cover", "weather.temp", "weather.symbol", "weather.wind", "weather.humidity"].contains(id) }
}

// MARK: - Gallery

/// Ukishima's own widgets as cards with a live preview, to add to the dock and to adjust.
struct UkishimaWidgetGallery: View {
    let display: String
    let edit: (String) -> Void
    var query: String = ""
    var includesWeb = true
    /// A category chosen outside, as in Ichiba's sidebar: then no filter chips.
    var category: String? = nil
    /// Only widgets in use on one of the connected displays, as in Ichiba's "Installiert".
    var usedOnly = false
    /// Off where apps are listed apart: their mini widgets stay out of this list.
    var includesApps = true
    /// Ichiba adds and removes; adjusting happens in the dock's settings.
    var showsEdit = true
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @State private var chosen = ""

    private var shownCategory: String { category ?? chosen }

    private var entries: [UkishimaWidgetCatalog.Entry] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let used = usedOnly ? UkishimaWidgetCatalog.usedIDs : []
        return UkishimaWidgetCatalog.entries.filter { entry in
            (!usedOnly || used.contains(entry.id)) && (includesApps || !entry.isApp)
                && (includesWeb || entry.listed)
                && (shownCategory.isEmpty || entry.category == shownCategory)
                && (needle.isEmpty || entry.title.localizedCaseInsensitiveContains(needle)
                    || entry.description.localizedCaseInsensitiveContains(needle))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if category == nil && !usedOnly {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("Alle", value: "")
                    ForEach(UkishimaWidgetCatalog.categories(includesWeb: includesWeb),
                            id: \.self) { chip($0, value: $0) }
                }
            }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(entries) { entry in
                    UkishimaWidgetCard(entry: entry, display: display, edit: edit, removable: usedOnly, showsEdit: showsEdit)
                }
            }
        }
    }

    private func chip(_ title: String, value: String) -> some View {
        let isChosen = chosen == value
        return Button(title) { chosen = value }
            .buttonStyle(IchibaPillStyle(kind: isChosen ? .primary : .neutral, width: nil))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// One widget: live on a dark stage, its name and use, and what to do with it.
struct UkishimaWidgetCard: View {
    let entry: UkishimaWidgetCatalog.Entry
    let display: String
    let edit: (String) -> Void
    /// In Ichiba's "Installiert": the widget leaves every dock, with all its copies.
    var removable = false
    var showsEdit = true
    @State private var confirming = false
    @State private var choosing = false
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var overview = UkishimaNotchOverview.shared

    /// Ichiba shows no "Anpassen", and there a widget can go to the dock or the notch.
    private var asksWhere: Bool { !showsEdit && !UkishimaDockSettings.isLayoutPiece(entry.id) }
    private var inNotch: Bool { overview.items.contains(entry.id) }

    private func addToDock(on target: String? = nil) {
        withAnimation(.easeOut(duration: 0.2)) { settings.add(entry.id, on: target ?? display) }
    }

    /// The displays that show a dock; with more than one, Ichiba asks which.
    private var dockScreens: [NSScreen] {
        NSScreen.screens.filter { settings.display(of: $0).shown }
    }

    private func placedText(_ count: Int) -> String? {
        var parts: [String] = []
        if count > 0 { parts.append("\(count)× im Dock") }
        if inNotch { parts.append("in der Notch") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Where the widget goes: the dock, the notch's overview, or both one after the other.
    private var placeChoice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wohin soll „\(entry.title)“?").font(.headline)
            if dockScreens.count > 1 {
                ForEach(dockScreens, id: \.self) { screen in
                    let id = UkishimaDockSettings.displayID(screen)
                    Button("Dock auf \(UkishimaDockScreens.title(screen))") { addToDock(on: id); choosing = false }
                        .buttonStyle(IchibaPillStyle(kind: .primary, width: 260))
                }
            } else {
                Button("Ins Dock") { addToDock(on: dockScreens.first.map(UkishimaDockSettings.displayID)); choosing = false }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: 260))
            }
            Button(inNotch ? "Schon in der Notch" : "In die Notch-Übersicht") {
                overview.add(entry.id); choosing = false
            }
            .buttonStyle(IchibaPillStyle(kind: .neutral, width: 260))
            .disabled(inNotch)
        }
        .padding(16)
    }

    var body: some View {
        // In Ichiba the count covers every dock; in a dock's own gallery only that dock.
        let looks = asksWhere ? dockScreens.map { settings.display(of: $0) } : [settings.display(display)]
        let count = looks.map { look in
            look.widgets.filter { UkishimaWidgetID.base($0) == entry.id }.count
                + (UkishimaDockSettings.isLayoutPiece(entry.id) ? look.widgets.filter { $0.hasPrefix(entry.id + ".") }.count : 0)
        }.reduce(0, +)
        VStack(alignment: .leading, spacing: 10) {
            UkishimaWidgetStage(id: entry.id, icon: 56, height: 96, display: display)
                // Drag it straight onto a page of the dock above.
                .draggable(UkishimaWidgetID.newPrefix + entry.id) {
                    UkishimaDockWidgetView(id: entry.id, vertical: false, width: settings.width(of: entry.id, on: display), display: display)
                        .environment(\.dockIcon, 44)
                        .environment(\.colorScheme, .dark)
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.title).font(.headline)
                    if entry.isWeb {
                        // Installed from Ichiba, so it can be told apart from Ukishima's own of the same name.
                        Text(entry.isApp ? "App" : "Ichiba")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    }
                }
                Text(entry.description)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            HStack(spacing: 8) {
                if removable {
                    Button("Deinstallieren") { confirming = true }
                        .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
                } else {
                Button("Installieren") {
                    // Ichiba asks where it goes; the dock's own gallery adds it to that dock.
                    if asksWhere { choosing = true } else { addToDock() }
                }
                .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
                .popover(isPresented: $choosing, arrowEdge: .bottom) { placeChoice }
                }
                if showsEdit && !removable && !UkishimaDockSettings.isLayoutPiece(entry.id) {
                    Button("Anpassen") { edit(entry.id) }
                        .buttonStyle(IchibaPillStyle(kind: .neutral, width: IchibaStyle.buttonWidth))
                }
                if let placed = placedText(count) {
                    Text(placed).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .alert("„\(entry.title)“ deinstallieren?", isPresented: $confirming) {
            Button("Deinstallieren", role: .destructive) { withAnimation { settings.forget(entry.id) } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Es verschwindet mit allen Kopien von jedem Bildschirm und aus jeder Einrichtung. In der Galerie kannst du es jederzeit wieder installieren.")
        }
    }
}

/// A widget live, on the black of the dock, so its colours read as in the
/// dock. A widget wider than the stage is scaled down to fit, never cut.
struct UkishimaWidgetStage: View {
    let id: String
    let icon: CGFloat
    let height: CGFloat
    /// Shows the widget's look on this display; nil for the look on every display.
    var display: String? = nil
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @State private var natural = CGSize.zero

    var body: some View {
        GeometryReader { proxy in
            let room = CGSize(width: proxy.size.width - 24, height: proxy.size.height - 16)
            let scale = natural.width > 0 && natural.height > 0
                ? min(1, room.width / natural.width, room.height / natural.height) : 1
            UkishimaDockWidgetView(id: id, vertical: false, width: settings.width(of: id, on: display), display: display)
                .allowsHitTesting(false)
                .environment(\.dockIcon, icon)
                .environment(\.colorScheme, .dark)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - Editor

/// The editor in a sheet, from the dock's settings page.
struct UkishimaWidgetEditorSheet: View {
    let id: String
    let display: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                UkishimaWidgetEditor(id: id, display: display).padding(22)
            }
            Divider()
            HStack {
                Spacer()
                Button("Fertig") { dismiss() }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: IchibaStyle.buttonWidth))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 640)
    }
}

/// Where a widget sits and how it looks: display and page, width,
/// background, accent and its own options. Shared by the dock's settings and Ichiba.
struct UkishimaWidgetEditor: View {
    let id: String
    @State var display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared

    private var style: UkishimaWidgetStyle { settings.style(of: id, on: display) }
    private var ownLook: Bool { settings.hasOwnLook(id, on: display) }
    private var multipleScreens: Bool { NSScreen.screens.count > 1 }
    private var look: UkishimaDockDisplay { settings.display(display) }
    /// A web widget draws itself; a blueprint takes colours and options like Ukishima's own widgets.
    private var isWeb: Bool { id.hasPrefix("web.") && UkishimaBlueprints.widget(for: id) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(UkishimaWidgetCatalog.title(id)).font(.title2.bold())
                if let text = UkishimaBuiltInWidgets.descriptions[UkishimaWidgetID.kind(id)] {
                    Text(text).font(.callout).foregroundStyle(.secondary)
                }
            }
            UkishimaWidgetStage(id: id, icon: 72, height: 124, display: display)

            SettingsCard(title: "Platz") {
                if NSScreen.screens.count > 1 {
                    SettingsRow(symbol: "display", title: "Bildschirm") {
                        Picker("Bildschirm", selection: $display) {
                            ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, screen in
                                Text(UkishimaDockScreens.title(screen)).tag(UkishimaDockSettings.displayID(screen))
                            }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                SettingsRow(symbol: "square.grid.2x2", title: "Im Dock",
                            caption: look.showsWidgets ? nil : "Dieser Bildschirm zeigt gerade nur Apps.") {
                    Toggle("Im Dock", isOn: Binding(get: { look.widgets.contains(id) },
                                                    set: { on in if on != look.widgets.contains(id) { settings.toggleWidget(id, on: display) } }))
                        .labelsHidden()
                }
                SettingsRow(symbol: "rectangle.split.3x1", title: "Seite",
                            caption: "Weitere Seiten erreichst du im Dock durch Wischen.") {
                    Picker("Seite", selection: pageBinding) {
                        ForEach(0..<look.widgetPages.count, id: \.self) { Text("Seite \($0 + 1)").tag($0) }
                        Text("Neue Seite").tag(look.widgetPages.count)
                    }
                    .labelsHidden().fixedSize()
                }
            }

            if multipleScreens {
                SettingsCard(title: "Aussehen gilt für") {
                    HStack(spacing: 10) {
                        UkishimaChoiceCard(title: "Alle Bildschirme", selected: !ownLook) {
                            settings.setOwnLook(false, of: id, on: display)
                        } picture: {
                            UkishimaLookScopePicture(own: false, selected: !ownLook)
                        }
                        UkishimaChoiceCard(title: "Nur diesen Bildschirm", selected: ownLook) {
                            settings.setOwnLook(true, of: id, on: display)
                        } picture: {
                            UkishimaLookScopePicture(own: true, selected: ownLook)
                        }
                    }
                    Text(ownLook
                         ? "Breite und Farben gelten nur hier. Die anderen Bildschirme behalten ihr Aussehen."
                         : "Breite und Farben gelten überall. Für einen Bildschirm allein wähle „Nur diesen Bildschirm“.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if UkishimaWidgetID.base(id).hasPrefix("weather") {
                SettingsCard(title: "Ort") { UkishimaWeatherPlaceField() }
            }

            if UkishimaWidgetCatalog.hasWidth(id) {
                SettingsCard(title: "Breite") {
                    HStack(spacing: 10) {
                        ForEach(UkishimaDockWidth.allCases) { width in
                            let chosen = settings.width(of: id, on: display) == width
                            UkishimaChoiceCard(title: width.title, selected: chosen) {
                                settings.setWidth(width, of: id, on: display)
                            } picture: {
                                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(pictureMark(chosen))
                                    .frame(width: width == .narrow ? 30 : width == .normal ? 48 : 68, height: 22)
                            }
                        }
                    }
                }
            }

            SettingsCard(title: "Hintergrund") {
                let chosenBackground = style.background ?? "standard"
                let setBackground: (String?) -> Void = { value in
                    settings.setStyle(of: id, on: display) { $0.background = value == "standard" ? nil : value }
                }
                UkishimaSwatchGroup(title: "Dunkel", swatches: UkishimaWidgetPalette.dark,
                                    selected: chosenBackground, choose: setBackground)
                UkishimaSwatchGroup(title: "Kräftig", swatches: UkishimaWidgetPalette.bold,
                                    selected: chosenBackground, choose: setBackground)
                UkishimaSwatchGroup(title: "Hell", swatches: UkishimaWidgetPalette.light,
                                    selected: chosenBackground, choose: setBackground)
                UkishimaFreeColorRow(title: "Eigene Farbe", hex: style.background,
                                     fallback: UkishimaWidgetPalette.background(style.background) ?? DockMetrics.tile,
                                     choose: setBackground)
                Text("Auf hellen Farben wird die Schrift dunkel, damit sie lesbar bleibt.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !isWeb {
                SettingsCard(title: "Akzentfarbe") {
                    let setAccent: (String?) -> Void = { value in settings.setStyle(of: id, on: display) { $0.accent = value } }
                    UkishimaSwatchRow(swatches: UkishimaWidgetPalette.accents, selected: style.accent,
                                      automatic: "Automatisch", choose: setAccent)
                    UkishimaFreeColorRow(title: "Eigene Farbe", hex: style.accent,
                                         fallback: UkishimaWidgetPalette.accent(style.accent) ?? DockMetrics.accentOnBlack,
                                         choose: setAccent)
                    Text("Automatisch nimmt das Rot von Ukishima, bei Systemwerten die Farbe des Zustands.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let variants = UkishimaBuiltInWidgets.variants(id) {
                SettingsCard(title: "Darstellung") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                        ForEach(Array(variants.choices.enumerated()), id: \.offset) { _, choice in
                            let chosen = (style[keyPath: variants.key] ?? variants.fallback) == choice.value
                            UkishimaChoiceCard(title: choice.title, selected: chosen) {
                                settings.setStyle(of: id, on: display) {
                                    $0[keyPath: variants.key] = choice.value == variants.fallback ? nil : choice.value
                                }
                            } picture: {
                                UkishimaVariantPicture(id: id, style: {
                                    var shown = style
                                    shown[keyPath: variants.key] = choice.value
                                    return shown
                                }(), display: display)
                            }
                        }
                    }
                }
            }

            if UkishimaBuiltInWidgets.hasSymbols(id) {
                SettingsCard(title: "Symbole") {
                    HStack(spacing: 10) {
                        ForEach(Array([("color", "Eigene Farben"), ("accent", "Akzentfarbe"), ("mono", "Wie die Schrift")].enumerated()), id: \.offset) { _, item in
                            let value = item.0, title = item.1
                            let chosen = (style.iconStyle ?? "color") == value
                            UkishimaChoiceCard(title: title, selected: chosen) {
                                settings.setStyle(of: id, on: display) { $0.iconStyle = value == "color" ? nil : value }
                            } picture: {
                                UkishimaSymbolStylePicture(mode: value, style: style)
                            }
                        }
                    }
                    Text("Auf kräftigen Hintergründen wirken Symbole in Akzent- oder Schriftfarbe oft ruhiger.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            let options = UkishimaBuiltInWidgets.options(id)
            if !options.isEmpty {
                SettingsCard(title: "Optionen") {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        SettingsRow(symbol: "slider.horizontal.3", title: option.title) {
                            Toggle(option.title, isOn: Binding(get: { style[keyPath: option.key] ?? option.fallback },
                                                               set: { value in settings.setStyle(of: id, on: display) { $0[keyPath: option.key] = value } }))
                                .labelsHidden()
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("Aussehen zurücksetzen") {
                    settings.setStyle(of: id, on: display) { $0 = UkishimaWidgetStyle() }
                    settings.setWidth(.normal, of: id, on: display)
                }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                .disabled(style == UkishimaWidgetStyle() && settings.width(of: id, on: display) == .normal)
            }
        }
    }

    private var pageBinding: Binding<Int> {
        Binding(get: { look.page(of: id) ?? (settings.widgetPage[display] ?? 0) },
                set: { page in settings.place(id, onPage: page, on: display) })
    }
}

/// Round colour swatches, with an optional first one for "no choice".
struct UkishimaSwatchRow: View {
    let swatches: [UkishimaWidgetPalette.Swatch]
    let selected: String?
    let automatic: String?
    let choose: (String?) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let automatic {
                swatch(id: nil, title: automatic) {
                    Circle().fill(AngularGradient(colors: [.red, .yellow, .green, .blue, .purple, .red], center: .center))
                }
            }
            ForEach(swatches) { item in
                swatch(id: item.id, title: item.title) { Circle().fill(item.color) }
            }
            Spacer(minLength: 0)
        }
    }

    private func swatch<Fill: View>(id: String?, title: String, @ViewBuilder fill: () -> Fill) -> some View {
        let chosen = selected == id
        return Button { choose(id) } label: {
            fill()
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                .padding(3)
                .overlay(Circle().strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Two screens: both tinted for one look everywhere, one tinted for a look of its own.
private struct UkishimaLookScopePicture: View {
    let own: Bool
    let selected: Bool

    var body: some View {
        HStack(spacing: 6) {
            screen(marked: true)
            screen(marked: !own)
        }
    }

    private func screen(marked: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(pictureFill(selected))
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(marked ? pictureMark(selected) : Color.secondary.opacity(0.35))
                    .frame(width: 18, height: 6)
                    .padding(4)
            }
            .frame(width: 40, height: 28)
    }
}

/// A labelled row of swatches.
struct UkishimaSwatchGroup: View {
    let title: String
    let swatches: [UkishimaWidgetPalette.Swatch]
    let selected: String?
    let choose: (String?) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            UkishimaSwatchRow(swatches: swatches, selected: selected, automatic: nil, choose: choose)
        }
    }
}

/// Any colour, picked in the system colour panel and stored as "#RRGGBB".
struct UkishimaFreeColorRow: View {
    let title: String
    let hex: String?
    let fallback: Color
    let choose: (String?) -> Void

    var body: some View {
        let custom = Color(ukishimaHex: hex) != nil
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            ColorPicker(title, selection: Binding(get: { Color(ukishimaHex: hex) ?? fallback },
                                                  set: { choose($0.ukishimaHex) }),
                        supportsOpacity: false)
                .labelsHidden()
            if custom {
                Text(hex ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A weather symbol on the widget's own background, in one of the three symbol styles.
private struct UkishimaSymbolStylePicture: View {
    let mode: String
    let style: UkishimaWidgetStyle

    var body: some View {
        let look = lookForPicture
        Group {
            if look.colorfulSymbols {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor)
            } else {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.monochrome).foregroundStyle(look.symbolColor(.white))
            }
        }
        .font(.system(size: 22))
        .frame(width: 56, height: 40)
        .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var background: Color { UkishimaWidgetPalette.background(style.background) ?? DockMetrics.tile }

    private var lookForPicture: DockWidgetLook {
        var shown = style
        shown.iconStyle = mode == "color" ? nil : mode
        let luminance = background.ukishimaLuminance
        return DockWidgetLook(style: shown).on(light: luminance > 0.18, luminance: luminance)
    }
}

/// The widget itself, small, drawn in one of its looks.
private struct UkishimaVariantPicture: View {
    let id: String
    let style: UkishimaWidgetStyle
    let display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @State private var natural = CGSize.zero

    var body: some View {
        GeometryReader { proxy in
            let scale = natural.width > 0 ? min(1, proxy.size.width / natural.width, proxy.size.height / natural.height) : 1
            UkishimaDockWidgetView(id: id, vertical: false, width: settings.width(of: id, on: display),
                                   display: display, styleOverride: style)
                .allowsHitTesting(false)
                .environment(\.dockIcon, 40)
                .environment(\.colorScheme, .dark)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: 46)
        .accessibilityHidden(true)
    }
}
