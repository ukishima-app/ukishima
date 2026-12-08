// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The dock's settings in a window of their own: general switches, then
/// everything that belongs to one display of the current setup.
@MainActor
final class UkishimaDockSettingsWindow: NSObject, NSWindowDelegate {
    static let shared = UkishimaDockSettingsWindow()

    private var window: NSWindow?
    private var keepsAppRegular = false

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: UkishimaDockSettingsView())
            host.sizingOptions = []
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.title = "Dock-Einstellungen"
            window.setContentSize(NSSize(width: 560, height: 720))
            window.contentMinSize = NSSize(width: 480, height: 480)
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            window.center()
            self.window = window
        }
        if !keepsAppRegular {
            keepsAppRegular = true
            WindowActivationPolicy.retain()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if keepsAppRegular {
            keepsAppRegular = false
            WindowActivationPolicy.release()
        }
    }
}

private struct UkishimaDockSettingsView: View {
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @State private var screens = NSScreen.screens
    @State private var selected: String = UkishimaDockSettings.displayID(NSScreen.screens.first ?? NSScreen.main!)

    var body: some View {
        Form {
            Section {
                Toggle("Ukishima-Dock anzeigen", isOn: enabledBinding)
                Toggle("Automatisch ausblenden", isOn: $settings.autoHide)
                    .disabled(!settings.enabled)
                LabeledContent("System-Dock") {
                    Button("Zum System-Dock wechseln") { UkishimaDockSwitch.toSystemDock() }
                        .disabled(!settings.enabled)
                }
                .help("Zurück geht es mit einem Klick auf das Ukishima-Symbol im System-Dock.")
            } footer: {
                Text("Liegt das System-Dock an derselben Kante, bleibt es ausgeblendet, solange das Ukishima-Dock läuft.")
            }

            Section {
                if screens.count > 1 {
                    Picker("Bildschirm", selection: $selected) {
                        ForEach(Array(screens.enumerated()), id: \.offset) { index, screen in
                            Text(index == 0 ? "\(screen.localizedName) (Hauptbildschirm)" : screen.localizedName)
                                .tag(UkishimaDockSettings.displayID(screen))
                        }
                    }
                    Toggle("Dock auf diesem Bildschirm", isOn: binding(\.shown, relayout: true))
                } else if let screen = screens.first {
                    LabeledContent("Bildschirm", value: screen.localizedName)
                }
                Picker("Kante", selection: binding(\.edge, relayout: true)) {
                    ForEach(UkishimaDockEdge.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Inhalt", selection: contentBinding) {
                    ForEach(UkishimaDockContent.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Bildschirm")
            } footer: {
                Text(screens.count > 1
                     ? "Diese Einrichtung mit \(screens.count) Bildschirmen merkt sich ihre Einstellungen; beim An- und Abstecken wechseln sie von selbst."
                     : "Jede Bildschirm-Kombination merkt sich ihre eigenen Einstellungen.")
            }
            .disabled(!settings.enabled)

            Section("Größe") {
                LabeledContent("Höhe") {
                    HStack {
                        Slider(value: sizeBinding, in: Double(UkishimaDockSize.iconRange.lowerBound)...Double(UkishimaDockSize.iconRange.upperBound))
                        Text("\(Int(look.icon)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                }
                Picker("Feste Größe", selection: presetBinding) {
                    Text("Eigene").tag(UkishimaDockSize?.none)
                    ForEach(UkishimaDockSize.allCases) { Text("\($0.title) (\(Int($0.icon)))").tag(UkishimaDockSize?.some($0)) }
                }
            }
            .disabled(!settings.enabled || !look.shown)

            Section {
                LabeledContent("Deckkraft") {
                    HStack {
                        Slider(value: opacityBinding, in: 0.3...1)
                        Text("\(Int((look.opacity * 100).rounded())) %").monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                }
                Toggle("Milchglas", isOn: glassBinding)
            } header: {
                Text("Hintergrund")
            } footer: {
                Text("Gilt nur für die Leiste. Widgets bleiben deckend; mit Milchglas bleibt Schrift auch bei wenig Deckkraft lesbar.")
            }
            .disabled(!settings.enabled || !look.shown)

            Section {
                ForEach(Array(look.widgetPages.enumerated()), id: \.offset) { index, page in
                    LabeledContent(look.widgetPages.count > 1 ? "Seite \(index + 1)" : "Widgets") {
                        Text(page.isEmpty ? "Keine" : page.map(title).joined(separator: ", "))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
                ForEach(categories, id: \.self) { category in
                    DisclosureGroup(category) {
                        ForEach(widgets(in: category), id: \.id) { widget in
                            Toggle(widget.title, isOn: widgetBinding(widget.id))
                        }
                    }
                }
            } header: {
                Text("Widgets")
            } footer: {
                Text("Neue Widgets kommen auf die Seite, die gerade zu sehen ist. Seiten und Reihenfolge änderst du per Rechtsklick auf ein Widget im Dock.")
            }
            .disabled(!settings.enabled || !look.shown || !look.showsWidgets)

            Section("Apps") {
                LabeledContent("Im Dock behalten") {
                    Button("App hinzufügen …") { settings.chooseApps() }
                }
            }
            .disabled(!settings.enabled)
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
            if !screens.contains(where: { UkishimaDockSettings.displayID($0) == selected }), let first = screens.first {
                selected = UkishimaDockSettings.displayID(first)
            }
        }
    }

    private var look: UkishimaDockDisplay { settings.display(selected) }

    // MARK: - Bindings

    private var enabledBinding: Binding<Bool> {
        Binding(get: { settings.enabled }, set: { on in
            if on, UkishimaDockSwitch.inSystemDock { UkishimaDockSwitch.toUkishimaDock() } else { settings.enabled = on }
        })
    }

    private func binding<Value>(_ path: WritableKeyPath<UkishimaDockDisplay, Value>, relayout: Bool = false) -> Binding<Value> {
        Binding(get: { look[keyPath: path] },
                set: { value in settings.update(selected, relayout: relayout) { $0[keyPath: path] = value } })
    }

    private var contentBinding: Binding<UkishimaDockContent> {
        Binding(get: { look.content }, set: { value in settings.update(selected) { $0.content = value } })
    }

    private var sizeBinding: Binding<Double> {
        Binding(get: { Double(look.icon) },
                set: { value in settings.update(selected) { $0.iconSize = value.rounded() } })
    }

    private var presetBinding: Binding<UkishimaDockSize?> {
        Binding(get: { look.iconSize == nil ? look.size : nil },
                set: { value in
                    guard let value else { return }
                    settings.update(selected) { $0.size = value; $0.iconSize = nil }
                })
    }

    private var opacityBinding: Binding<Double> {
        Binding(get: { look.opacity },
                set: { value in settings.update(selected) { $0.backgroundOpacity = value >= 0.995 ? nil : (value * 100).rounded() / 100 } })
    }

    private var glassBinding: Binding<Bool> {
        Binding(get: { look.usesGlass }, set: { value in settings.update(selected) { $0.glass = value } })
    }

    private func widgetBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { look.widgets.contains(id) },
                set: { on in if on != look.widgets.contains(id) { settings.toggleWidget(id, on: selected) } })
    }

    // MARK: - Widgets

    private var allWidgets: [(id: String, title: String, category: String)] {
        UkishimaDockSettings.builtInWidgets
            + store.widgets.map { (id: "web.\($0.id)", title: $0.manifest.name, category: "Aus dem Ichiba") }
    }

    private var categories: [String] {
        var seen: [String] = []
        for widget in allWidgets where !seen.contains(widget.category) { seen.append(widget.category) }
        return seen
    }

    private func widgets(in category: String) -> [(id: String, title: String, category: String)] {
        allWidgets.filter { $0.category == category }
    }

    private func title(_ id: String) -> String {
        allWidgets.first { $0.id == id }?.title ?? id
    }
}
