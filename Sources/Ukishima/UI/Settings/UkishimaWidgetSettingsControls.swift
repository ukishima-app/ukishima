// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

/// Settings for the Widgets page: every installed widget with its rights and
/// the settings its manifest declares.
struct UkishimaWidgetSettingsControls: View {
    @ObservedObject private var store = UkishimaWidgetStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            UkishimaNotchOverviewEditor()
            Divider()
            Text("Web-Widgets aus dem Ichiba").fontWeight(.semibold)
            if store.widgets.isEmpty {
                Text("Noch keine Widgets installiert.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.widgets) { widget in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(widget.manifest.name).fontWeight(.semibold)
                        if let version = widget.manifest.version {
                            Text(version).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("Darf: " + UkishimaWidgetInstaller.permissionLines(for: widget.manifest).joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let settings = widget.manifest.settings, !settings.isEmpty {
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                            ForEach(settings) { setting in
                                GridRow {
                                    Text(setting.label)
                                        .gridColumnAlignment(.leading)
                                    UkishimaWidgetSettingField(widget: widget, setting: setting)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
            HStack(spacing: 8) {
                Button("Ichiba öffnen") { IchibaWindowController.shared.show() }
                Button("Widget-Ordner öffnen") { store.openFolder() }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .onAppear { store.reload() }
    }
}

/// One setting. Text is saved on Return or when the field loses focus, so the
/// widget does not reload on every keystroke.
struct UkishimaWidgetSettingField: View {
    let widget: UkishimaWidget
    let setting: UkishimaWidgetSetting
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        switch setting.type {
        case .text:
            TextField(setting.label, text: $draft, prompt: setting.placeholder.map { Text($0) })
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .focused($focused)
                .onAppear { draft = store.value(of: setting, for: widget).text }
                .onSubmit { commit() }
                .onChange(of: focused) {
                    if !focused { commit() }
                }
        case .choice:
            Picker(setting.label, selection: Binding(
                get: { store.value(of: setting, for: widget).text },
                set: { store.setValue(.text($0), of: setting, for: widget) }
            )) {
                ForEach(setting.options ?? [], id: \.self) { option in
                    Text(option).tag(option)
                }
            }
            .labelsHidden()
            .frame(width: 220)
        case .toggle:
            Toggle(setting.label, isOn: Binding(
                get: { store.value(of: setting, for: widget).flag },
                set: { store.setValue(.flag($0), of: setting, for: widget) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
        }
    }

    private func commit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        store.setValue(.text(text), of: setting, for: widget)
    }
}

/// What the overview shows and in which order: Ukishima's cards, any dock
/// widget and the web widgets from Ichiba.
struct UkishimaNotchOverviewEditor: View {
    @ObservedObject private var overview = UkishimaNotchOverview.shared
    @ObservedObject private var store = UkishimaWidgetStore.shared

    private var missingCards: [UkishimaNotchOverview.Card] {
        UkishimaNotchOverview.cards.filter { !overview.items.contains($0.id) }
    }

    private func entries(in category: String) -> [UkishimaWidgetCatalog.Entry] {
        UkishimaWidgetCatalog.entries.filter {
            $0.category == category && $0.id != "divider" && $0.id != "spacer" && !overview.items.contains($0.id)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("In der Übersicht").fontWeight(.semibold)
            if overview.items.isEmpty {
                Text("Die Übersicht ist leer.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(overview.items.enumerated()), id: \.element) { item in
                HStack(spacing: 10) {
                    Text(UkishimaNotchOverview.title(item.element))
                    Spacer()
                    Button { overview.move(item.offset, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(item.offset == 0)
                        .help("Nach vorn")
                    Button { overview.move(item.offset, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(item.offset == overview.items.count - 1)
                        .help("Nach hinten")
                    Button { overview.remove(at: item.offset) } label: { Image(systemName: "minus.circle") }
                        .help("Aus der Übersicht entfernen")
                }
                .buttonStyle(.borderless)
            }
            Menu("Hinzufügen") {
                if !missingCards.isEmpty {
                    Section("Karten") {
                        ForEach(missingCards, id: \.id) { card in
                            Button(card.title) { overview.add(card.id) }
                        }
                    }
                }
                ForEach(UkishimaWidgetCatalog.categories(), id: \.self) { category in
                    let list = entries(in: category)
                    if !list.isEmpty {
                        Section(category) {
                            ForEach(list) { entry in
                                Button(entry.title) { overview.add(entry.id) }
                            }
                        }
                    }
                }
            }
            .fixedSize()
            Text("Karten und Widgets stehen nebeneinander in einer Höhe. Was nicht mehr passt, lässt sich seitlich scrollen.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
