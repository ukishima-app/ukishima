// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

/// Settings for the Widgets page: every installed widget with its rights and
/// the settings its manifest declares.
struct UkishimaWidgetSettingsControls: View {
    @ObservedObject private var store = UkishimaWidgetStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
