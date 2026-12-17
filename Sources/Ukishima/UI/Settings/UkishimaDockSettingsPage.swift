// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The tabs of the dock's settings page.
enum UkishimaDockSettingsTab: String, CaseIterable, Identifiable {
    case layout, widgets, apps, behavior
    var id: String { rawValue }
    var title: String {
        switch self {
        case .layout: return "Darstellung"
        case .widgets: return "Widgets"
        case .apps: return "Apps"
        case .behavior: return "Verhalten"
        }
    }
}

/// Opens the dock's page in Ukishima's settings, on a tab or straight at
/// one widget's editor.
@MainActor
final class UkishimaDockSettingsRoute: ObservableObject {
    static let shared = UkishimaDockSettingsRoute()
    @Published var tab: UkishimaDockSettingsTab?
    @Published var widget: String?
    /// A card to scroll to, such as "toolbar"; always on the main display's settings.
    @Published var anchor: String?

    static func open(tab: UkishimaDockSettingsTab? = nil, widget: String? = nil, anchor: String? = nil) {
        // A widget's look is set at the dock itself, not in the settings.
        if let widget {
            UkishimaDockEditor.shared.customize(widget, on: UkishimaDockScreens.mainID)
            return
        }
        shared.tab = widget == nil ? tab : .widgets
        shared.widget = widget
        shared.anchor = anchor
        SettingsRouter.shared.page = .ukishimaDock
        appDelegate()?.openSettingsWindow()
    }
}

/// The dock's row in the settings sidebar, under the basics.
enum UkishimaDockSidebar {
    static var item: SettingsSidebarItem {
        SettingsSidebarItem(id: .page(.ukishimaDock), destination: FeatureSettingsDestination(.ukishimaDock),
                            title: "Ukishima-Dock", icon: "dock.rectangle")
    }
}

/// The page's top level: per display, or for every dock.
private enum UkishimaDockSection: String, CaseIterable, Identifiable {
    case screens, apps, behavior
    var id: String { rawValue }
}

struct UkishimaDockSettingsPage: View {
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var route = UkishimaDockSettingsRoute.shared
    @State private var section: UkishimaDockSection = .screens
    /// Within "Bildschirme": the look or the widgets of the chosen display.
    @State private var tab: UkishimaDockSettingsTab = .layout
    @State private var selected = UkishimaDockScreens.mainID

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Ukishima-Dock").font(.title2.bold())
                    Text("Apps und Widgets in einer Leiste, für jeden Bildschirm und jede Einrichtung eigens eingestellt.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Toggle("Ukishima-Dock anzeigen", isOn: enabledBinding)
                    .labelsHidden().toggleStyle(.switch)
                    .accessibilityLabel("Ukishima-Dock anzeigen")
            }
            // First the displays, then what holds for every dock. Fixed tabs:
            // their number never changes, so the bar keeps its size.
            Picker("Bereich", selection: $section) {
                ForEach(UkishimaDockSection.allCases) { Text(title(of: $0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if section == .screens {
                UkishimaDockScreenBar(selected: $selected)
                Picker("Einstellungen des Bildschirms", selection: $tab) {
                    Text("Darstellung").tag(UkishimaDockSettingsTab.layout)
                    Text("Widgets").tag(UkishimaDockSettingsTab.widgets)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch section {
                    case .screens:
                        if !look.shown { UkishimaDockOffNotice(display: selected) }
                        if tab == .widgets {
                            UkishimaDockWidgetsTab(selected: $selected, edit: { UkishimaDockEditor.shared.customize($0, on: selected) })
                        } else {
                            UkishimaDockLayoutTab(selected: $selected)
                        }
                    case .apps: UkishimaDockAppsTab()
                    case .behavior: UkishimaDockBehaviorTab()
                    }
                }
                .disabled(!settings.enabled)
                .padding(.bottom, 22)
            }
            .id("\(section)|\(tab)")
            .onAppear { scrollToAnchor(proxy) }
            .onChange(of: route.anchor) { _, _ in scrollToAnchor(proxy) }
            }
        }
        .padding(.horizontal, 22).padding(.top, 22)
        .onAppear(perform: consumeRoute)
        .onChange(of: route.tab) { _, _ in consumeRoute() }
        .onChange(of: route.widget) { _, _ in consumeRoute() }
    }

    private var look: UkishimaDockDisplay { settings.display(selected) }

    /// A jump from the tour: the main display, the card it talks about at the top.
    private func scrollToAnchor(_ proxy: ScrollViewProxy) {
        guard let anchor = route.anchor else { return }
        selected = UkishimaDockScreens.mainID
        // After the page has switched to its tab and laid out the cards.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(anchor, anchor: .top) }
            route.anchor = nil
        }
    }

    private func title(of section: UkishimaDockSection) -> String {
        switch section {
        case .screens: return NSScreen.screens.count > 1 ? "Bildschirme" : "Dock"
        case .apps: return "Apps"
        case .behavior: return "Verhalten"
        }
    }

    /// Opens the section a tab belongs to.
    private func show(_ target: UkishimaDockSettingsTab) {
        switch target {
        case .layout, .widgets: section = .screens; tab = target
        case .apps: section = .apps
        case .behavior: section = .behavior
        }
    }

    private func consumeRoute() {
        if let target = route.tab { show(target); route.tab = nil }
        if let widget = route.widget {
            show(.widgets)
            route.widget = nil
            UkishimaDockEditor.shared.customize(widget, on: selected)
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { settings.enabled }, set: { on in
            if on, UkishimaDockSwitch.inSystemDock { UkishimaDockSwitch.toUkishimaDock() } else { settings.enabled = on }
        })
    }
}

// MARK: - Displays

/// The connected displays, in the order macOS lists them.
@MainActor
enum UkishimaDockScreens {
    static var mainID: String { NSScreen.screens.first.map(UkishimaDockSettings.displayID) ?? "" }

    static func title(_ screen: NSScreen) -> String {
        screen == NSScreen.screens.first ? "\(screen.localizedName) (Haupt)" : screen.localizedName
    }
}

/// The displays as cards, drawn in their proportions with their dock on them:
/// fixed at the top of the page, so every tab shows the chosen display's settings.
/// Only shown with more than one display.
struct UkishimaDockScreenBar: View {
    @Binding var selected: String
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @State private var screens = NSScreen.screens

    var body: some View {
        Group {
            if screens.count > 1 {
                SettingsCard(title: "Docks") {
                    // A card per display to choose it, with its own switch for its dock.
                    HStack(spacing: 10) {
                        ForEach(Array(screens.enumerated()), id: \.offset) { _, screen in
                            let id = UkishimaDockSettings.displayID(screen)
                            let shown = settings.display(id).shown
                            UkishimaChoiceCard(title: UkishimaDockScreens.title(screen), selected: selected == id) {
                                selected = id
                            } picture: {
                                UkishimaScreenPicture(aspect: screen.frame.width / max(1, screen.frame.height),
                                                      look: settings.display(id), selected: selected == id)
                                    .opacity(shown ? 1 : 0.45)
                            }
                            .overlay(alignment: .topTrailing) {
                                Toggle("Dock auf \(UkishimaDockScreens.title(screen))", isOn: Binding(
                                    get: { shown },
                                    set: { value in settings.update(id, relayout: true) { $0.shown = value } }))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)
                                    .padding(8)
                                    .help(shown ? "Dock auf diesem Bildschirm ausschalten" : "Dock auf diesem Bildschirm einschalten")
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        Button("Nur Hauptbildschirm") { setAll { $0 == 0 } }
                        Button("Alle Bildschirme") { setAll { _ in true } }
                        Spacer(minLength: 12)
                        Text("Jede Einrichtung merkt sich ihre Docks.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .controlSize(.small)
                }
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refresh()
        }
    }

    /// Turns the dock on or off on each display at once, by its place in the list.
    private func setAll(_ shown: (Int) -> Bool) {
        for (index, screen) in screens.enumerated() {
            let value = shown(index)
            settings.update(UkishimaDockSettings.displayID(screen), relayout: true) { $0.shown = value }
        }
    }

    private func refresh() {
        screens = NSScreen.screens
        if !screens.contains(where: { UkishimaDockSettings.displayID($0) == selected }) {
            selected = UkishimaDockScreens.mainID
        }
    }
}

/// Shown on every tab while the chosen display has no dock.
private struct UkishimaDockOffNotice: View {
    let display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared

    var body: some View {
        SettingsCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auf diesem Bildschirm ist kein Dock").font(.headline)
                    Text("Widgets und Apps lassen sich einstellen, sobald hier ein Dock ist.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button("Dock einschalten") { settings.update(display, relayout: true) { $0.shown = true } }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: nil))
            }
        }
    }
}

// MARK: - Darstellung

private struct UkishimaDockLayoutTab: View {
    @Binding var selected: String
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @AppStorage(IchibaAutoUpdate.key, store: UkishimaDockSettings.defaults) private var ichibaAutoUpdate = true

    private var look: UkishimaDockDisplay { settings.display(selected) }

    var body: some View {

        SettingsCard(title: "Position") {
            SettingsRow(symbol: "display", title: "Dock auf diesem Bildschirm",
                        caption: "Aus, bleibt dieser Bildschirm ohne Ukishima-Dock.") {
                Toggle("Dock auf diesem Bildschirm", isOn: binding(\.shown, relayout: true)).labelsHidden()
            }
            HStack(spacing: 10) {
                ForEach(UkishimaDockEdge.allCases) { edge in
                    UkishimaChoiceCard(title: edge.title, selected: look.edge == edge) {
                        settings.update(selected, relayout: true) { $0.edge = edge }
                    } picture: {
                        UkishimaEdgePicture(edge: edge, selected: look.edge == edge)
                    }
                }
            }
            .disabled(!look.shown)
        }

        SettingsCard(title: "Inhalt") {
            HStack(spacing: 10) {
                ForEach([UkishimaDockContent.apps, .mixed, .widgets], id: \.self) { content in
                    UkishimaChoiceCard(title: content.title, selected: look.content == content) {
                        settings.update(selected) { $0.content = content }
                    } picture: {
                        UkishimaContentPicture(content: content, selected: look.content == content)
                    }
                }
            }
            Text("So kann ein Bildschirm nur Apps zeigen, ein anderer nur Widgets.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .disabled(!look.shown)

        SettingsCard(title: "Größe") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 10)], spacing: 10) {
                ForEach(UkishimaDockSize.allCases) { size in
                    let chosen = look.iconSize == nil && look.size == size
                    UkishimaChoiceCard(title: size.title, selected: chosen) {
                        settings.update(selected) { $0.size = size; $0.iconSize = nil }
                    } picture: {
                        UkishimaSizePicture(icon: size.icon, selected: chosen)
                    }
                }
            }
            SettingsRow(symbol: "arrow.up.and.down", title: "Eigene Höhe",
                        caption: "Oder an der Oberkante des Docks ziehen.") {
                HStack(spacing: 8) {
                    Slider(value: sizeBinding, in: Double(UkishimaDockSize.iconRange.lowerBound)...Double(UkishimaDockSize.iconRange.upperBound))
                        .frame(width: 150)
                        .accessibilityLabel("Eigene Höhe")
                    Text("\(Int(look.icon)) pt").monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
        .disabled(!look.shown)

        SettingsCard(title: "Kennzeichen") {
            SettingsRow(symbol: "app.badge", title: "Zahlen an App-Symbolen",
                        caption: "Zeigt wie im macOS-Dock, wie viele Mitteilungen eine App hat, etwa ungelesene Nachrichten. Braucht die Bedienungshilfen-Freigabe.") {
                Toggle("Zahlen an App-Symbolen", isOn: $settings.appBadges).labelsHidden()
            }
        }

        SettingsCard(title: "Ichiba") {
            SettingsRow(symbol: "storefront", title: "Ichiba-Taste im Dock",
                        caption: "Öffnet Ichiba. Ein Rechtsklick zeigt deine installierten Apps.") {
                Toggle("Ichiba-Taste im Dock", isOn: $settings.ichibaKey).labelsHidden()
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", title: "Widgets automatisch aktualisieren",
                        caption: "Neue Versionen der Widgets aus Ichiba kommen von selbst, ohne neue Ukishima-Version. Braucht ein Update andere Rechte, wartet es in Ichiba auf deine Zustimmung.") {
                Toggle("Widgets automatisch aktualisieren", isOn: $ichibaAutoUpdate).labelsHidden()
            }
        }

        SettingsCard(title: "Werkzeugleiste") {
            SettingsRow(symbol: "rectangle.topthird.inset.filled", title: "Werkzeugleiste über dem Dock",
                        caption: look.edge == .bottom
                            ? "Eine Leiste so breit wie das Dock. Eine Taste im Dock blendet sie aus und wieder ein."
                            : "Nur für ein Dock an der unteren Kante.") {
                Toggle("Werkzeugleiste über dem Dock", isOn: Binding(get: { look.toolbarShown },
                                                                    set: { on in settings.update(selected) { $0.toolbar = on } }))
                    .labelsHidden()
            }
            SettingsRow(symbol: "app.badge", title: "Tasten der aktiven App",
                        caption: "Links in der Leiste, passend zur App im Vordergrund: "
                            + UkishimaAppKeys.supportedApps.joined(separator: ", ") + ".") {
                Toggle("Tasten der aktiven App", isOn: $settings.toolbarAppKeys)
                    .labelsHidden()
            }
            .disabled(!look.toolbarShown || look.edge != .bottom)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(UkishimaDockTool.allCases) { tool in
                    let on = settings.toolbarTools.contains(tool)
                    Button { settings.toggleTool(tool) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: tool.symbol)
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 26, height: 20)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(on ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12)))
                                .foregroundStyle(on ? Color.accentColor : .secondary)
                            Text(tool.title).foregroundStyle(on ? .primary : .secondary)
                            Spacer(minLength: 0)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? Color.accentColor : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .disabled(!look.toolbarShown || look.edge != .bottom)
            Text("Rechts in der Leiste, auf allen Bildschirmen gleich. Lautstärke und Helligkeit wiederholen sich beim Gedrückthalten. Tasten der Apps brauchen die Freigabe für Bedienungshilfen.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(!look.shown)
        .id("toolbar")

        SettingsCard(title: "Hintergrund") {
            UkishimaBackgroundPreview(look: look)
            SettingsRow(symbol: "circle.lefthalf.filled", title: "Deckkraft",
                        caption: "Gilt nur für die Leiste. Widgets bleiben deckend.") {
                HStack(spacing: 8) {
                    Slider(value: opacityBinding, in: 0.3...1).frame(width: 150)
                        .accessibilityLabel("Deckkraft")
                    Text("\(Int((look.opacity * 100).rounded())) %").monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
            SettingsRow(symbol: "camera.filters", title: "Milchglas",
                        caption: "Der Schreibtisch scheint verschwommen durch, mit Lichtkante oben.") {
                Toggle("Milchglas", isOn: Binding(get: { look.usesGlass },
                                                  set: { value in settings.update(selected) { $0.glass = value } }))
                    .labelsHidden()
            }
        }
        .disabled(!look.shown)
        .id("background")
    }

    private func binding<Value>(_ path: WritableKeyPath<UkishimaDockDisplay, Value>, relayout: Bool = false) -> Binding<Value> {
        Binding(get: { look[keyPath: path] },
                set: { value in settings.update(selected, relayout: relayout) { $0[keyPath: path] = value } })
    }

    private var sizeBinding: Binding<Double> {
        Binding(get: { Double(look.icon) },
                set: { value in settings.update(selected) { $0.iconSize = value.rounded() } })
    }

    private var opacityBinding: Binding<Double> {
        Binding(get: { look.opacity },
                set: { value in settings.update(selected) { $0.backgroundOpacity = value >= 0.995 ? nil : (value * 100).rounded() / 100 } })
    }
}

// MARK: - Widgets

private struct UkishimaDockWidgetsTab: View {
    @Binding var selected: String
    let edit: (String) -> Void
    @ObservedObject private var settings = UkishimaDockSettings.shared

    private var look: UkishimaDockDisplay { settings.display(selected) }

    var body: some View {

        SettingsCard(title: "Im Dock") {
            if !look.showsWidgets {
                SettingsRow(symbol: "eye.slash", title: "Dieser Bildschirm zeigt nur Apps",
                            caption: "Widgets erscheinen erst, wenn der Inhalt sie einschließt.") {
                    Button("Widgets zeigen") { settings.update(selected) { $0.content = .mixed } }
                        .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                }
            }
            SettingsRow(symbol: "hand.draw", title: "Im Dock bearbeiten",
                        caption: "Widgets direkt im Dock hinzufügen, verschieben und entfernen, mit allen Widgets, Trenner und Abstand in einer Leiste darüber. Auch per Rechtsklick auf ein Widget im Dock.") {
                Button { UkishimaDockEditor.shared.begin(on: selected) } label: { Label("Bearbeiten", systemImage: "square.and.pencil") }
                    .buttonStyle(IchibaPillStyle(kind: .primary, width: 160))
            }
            .disabled(!look.shown || !look.showsWidgets)
            // What the dock holds now, page by page; adding, moving and removing happen in the dock itself.
            ForEach(Array(look.widgetPages.enumerated()), id: \.offset) { index, page in
                VStack(alignment: .leading, spacing: 6) {
                    if look.widgetPages.count > 1 {
                        Text("Seite \(index + 1)").font(.subheadline.weight(.medium))
                    }
                    UkishimaDockPageStrip(widgets: page, page: index, display: selected, edit: edit)
                }
            }
            Text("Ein Klick auf ein Widget öffnet seine Farben, Variante und Breite direkt am Dock. Dort fügst du auch Widgets hinzu, verschiebst oder entfernst sie und legst neue Seiten an.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One widget page as the dock draws it, each widget live and clickable.
private struct UkishimaDockPageStrip: View {
    let widgets: [String]
    let page: Int
    let display: String
    let edit: (String) -> Void
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @State private var targeted = false
    @State private var targetedWidget: String?
    @State private var hovered: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if widgets.isEmpty {
                    Text("Noch keine Widgets")
                        .font(.callout).foregroundStyle(.white.opacity(0.7))
                        .frame(height: 44).padding(.horizontal, 8)
                }
                ForEach(widgets, id: \.self) { id in
                    // A plain tap target rather than a button, so a drag starts at once.
                    UkishimaDockWidgetView(id: id, vertical: false, width: settings.width(of: id, on: display), display: display)
                        .allowsHitTesting(false)
                        .contentShape(Rectangle())
                        .onTapGesture { if !UkishimaDockSettings.isLayoutPiece(id) { edit(id) } }
                        .overlay(alignment: .topLeading) {
                            if hovered == id {
                                Button { withAnimation(.easeOut(duration: 0.2)) { settings.toggleWidget(id, on: display) } } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .frame(width: 18, height: 18)
                                        .background(Circle().fill(Color(white: 0.35)))
                                        .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1))
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .offset(x: -5, y: -5)
                                .help("Aus dem Dock entfernen")
                                .accessibilityLabel("\(UkishimaWidgetCatalog.title(id)) entfernen")
                                .transition(.opacity)
                            }
                        }
                        .onHover { inside in
                            withAnimation(.easeOut(duration: 0.12)) { hovered = inside ? id : (hovered == id ? nil : hovered) }
                        }
                    .draggable(id) {
                        UkishimaDockWidgetView(id: id, vertical: false, width: settings.width(of: id, on: display), display: display)
                            .environment(\.dockIcon, 44)
                            .environment(\.colorScheme, .dark)
                    }
                    // Dropped on a widget, the new one goes before it; a line shows where.
                    .overlay(alignment: .leading) {
                        if targetedWidget == id {
                            Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 2).offset(x: -5.5)
                        }
                    }
                    .dropDestination(for: String.self) { items, _ in
                        guard let widget = items.first, widget != id, let at = widgets.firstIndex(of: id) else { return false }
                        withAnimation(.easeOut(duration: 0.2)) { settings.insert(widget, onPage: page, at: at, on: display) }
                        return true
                    } isTargeted: { inside in targetedWidget = inside ? id : (targetedWidget == id ? nil : targetedWidget) }
                    .help("\(UkishimaWidgetCatalog.title(id)) anpassen")
                    .accessibilityLabel("\(UkishimaWidgetCatalog.title(id)) anpassen")
                    .contextMenu {
                        Button("Anpassen …") { edit(id) }
                        Button("Nach links") { settings.move(id, by: -1, on: display) }
                            .disabled(settings.isFirstOnPage(id, on: display))
                        Button("Nach rechts") { settings.move(id, by: 1, on: display) }
                            .disabled(settings.isLastOnPage(id, on: display))
                        Divider()
                        Button("Entfernen") { settings.toggleWidget(id, on: display) }
                    }
                }
            }
            .padding(10)
            .environment(\.dockIcon, 44)
            .environment(\.colorScheme, .dark)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(targeted && targetedWidget == nil ? 1 : 0)
        }
        // Dropped anywhere else on the page, it goes to the end.
        .dropDestination(for: String.self) { items, _ in
            guard let widget = items.first else { return false }
            withAnimation(.easeOut(duration: 0.2)) { settings.insert(widget, onPage: page, at: widgets.count, on: display) }
            return true
        } isTargeted: { targeted = $0 }
    }
}

/// Trenner and Abstand right above the pages: drag one between two widgets,
/// or click it to put it at the end of the page shown now.
private struct UkishimaDockLayoutTools: View {
    let display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared

    var body: some View {
        HStack(spacing: 8) {
            Text("Werkzeuge").font(.subheadline).foregroundStyle(.secondary)
            tool("divider", title: "Trenner") {
                Capsule().fill(Color.primary.opacity(0.6)).frame(width: 2, height: 14)
            }
            tool("spacer", title: "Abstand") {
                Image(systemName: "arrow.left.and.right").font(.system(size: 11, weight: .semibold))
            }
            Text("Ziehen zwischen zwei Widgets oder klicken für das Ende der Seite.")
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private func tool<Glyph: View>(_ id: String, title: String, @ViewBuilder glyph: () -> Glyph) -> some View {
        let page = settings.widgetPage[display] ?? 0
        let mark = glyph()
        return Button {
            let look = settings.display(display)
            let target = min(page, max(0, look.widgetPages.count - 1))
            withAnimation(.easeOut(duration: 0.2)) {
                settings.insert(id, onPage: target, at: look.widgetPages.indices.contains(target) ? look.widgetPages[target].count : 0, on: display)
            }
        } label: {
            HStack(spacing: 6) {
                mark.frame(width: 14, height: 14)
                Text(title)
            }
        }
        .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
        .draggable(UkishimaWidgetID.newPrefix + id) {
            HStack(spacing: 6) { mark.frame(width: 14, height: 14); Text(title) }
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(Color.secondary.opacity(0.25)))
        }
        .help("\(title): ziehen oder klicken")
    }
}

/// An empty strip under the pages: a widget dropped here opens a new page.
private struct UkishimaDockNewPageDrop: View {
    let page: Int
    let display: String
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus.rectangle.on.rectangle")
            Text("Hierher ziehen für eine neue Seite")
        }
        .font(.callout)
        .foregroundStyle(targeted ? Color.accentColor : .secondary)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(targeted ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.06)))
        .dropDestination(for: String.self) { items, _ in
            guard let widget = items.first else { return false }
            withAnimation(.easeOut(duration: 0.2)) { settings.insert(widget, onPage: page, at: 0, on: display) }
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityHidden(true)
    }
}

// MARK: - Apps

private struct UkishimaDockAppsTab: View {
    @ObservedObject private var settings = UkishimaDockSettings.shared

    var body: some View {
        SettingsCard(title: "Im Dock behalten") {
            ForEach(settings.pinned, id: \.self) { token in
                if token.hasPrefix(UkishimaDockFolder.prefix),
                   let folder = settings.folder(String(token.dropFirst(UkishimaDockFolder.prefix.count))) {
                    SettingsRow(symbol: "folder", title: folder.name,
                                caption: folder.apps.isEmpty ? "Leer" : "\(folder.apps.count) Apps") {
                        Button("Umbenennen …") { settings.askToRename(folder: folder.id) }
                            .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                        removeButton("Ordner entfernen") { settings.remove(folder: folder.id) }
                    }
                } else {
                    HStack(spacing: 12) {
                        Image(nsImage: UkishimaAppInfo.icon(token))
                            .resizable().frame(width: 26, height: 26)
                        Text(UkishimaAppInfo.name(token))
                        Spacer(minLength: 12)
                        removeButton("Aus dem Dock entfernen") { settings.unpin(token) }
                    }
                }
            }
            HStack {
                Text("Apps lassen sich auch aus dem Finder aufs Dock ziehen.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Button("App hinzufügen …") { settings.chooseApps() }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
            }
        }
    }

    private func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.secondary.opacity(0.16)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Name and icon of an app by its bundle ID.
@MainActor
enum UkishimaAppInfo {
    static func url(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func name(_ bundleID: String) -> String {
        guard let url = url(bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func icon(_ bundleID: String) -> NSImage {
        guard let url = url(bundleID) else { return NSWorkspace.shared.icon(for: .application) }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Verhalten

private struct UkishimaDockBehaviorTab: View {
    @ObservedObject private var settings = UkishimaDockSettings.shared

    var body: some View {
        SettingsCard(title: "Ein- und Ausblenden") {
            SettingsRow(symbol: "rectangle.bottomhalf.inset.filled", title: "Automatisch ausblenden",
                        caption: "Das Dock kommt, sobald der Zeiger die Kante erreicht.") {
                Toggle("Automatisch ausblenden", isOn: $settings.autoHide).labelsHidden()
            }
        }
        SettingsCard(title: "System-Dock") {
            SettingsRow(symbol: "arrow.left.arrow.right", title: "Zum System-Dock wechseln",
                        caption: "Zurück geht es mit einem Klick auf das Ukishima-Symbol im System-Dock.") {
                Button("Wechseln") { UkishimaDockSwitch.toSystemDock() }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
            }
            SettingsRow(symbol: "dock.arrow.down.rectangle", title: "System-Dock an derselben Kante",
                        caption: "Bleibt ausgeblendet, solange das Ukishima-Dock dort läuft. An anderen Kanten bleibt es, wie es ist.") {
                EmptyView()
            }
        }
    }
}
