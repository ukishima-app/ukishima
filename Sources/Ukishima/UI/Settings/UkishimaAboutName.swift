// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

/// The app's name on the About page, with its Japanese spelling.
struct UkishimaAboutTitle: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(AppInfo.name).font(.title2.bold())
            Text("浮島").font(.title2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What the names Ukishima and Ichiba mean.
struct UkishimaNameSection: View {
    var body: some View {
        Section("Der Name") {
            UkishimaNameRow(
                kanji: "浮島", name: "Ukishima", meaning: "Schwebende Insel",
                parts: "浮 uki: schweben · 島 shima: Insel",
                text: "Ukishima liegt wie eine kleine Insel über deinem Schreibtisch: oben die Notch, unten das Dock.")
            UkishimaNameRow(
                kanji: "市場", name: "Ichiba", meaning: "Markt",
                parts: "市 ichi: Markt · 場 ba: Ort",
                text: "Im Ichiba holst du dir Widgets und bald auch Apps für Ukishima.")
        }
    }
}

private struct UkishimaNameRow: View {
    let kanji: String
    let name: String
    let meaning: String
    let parts: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(kanji)
                .font(.system(size: 26, weight: .regular))
                .frame(width: 64, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(name): \(meaning)").font(.headline)
                Text(parts).font(.callout).foregroundStyle(.secondary)
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
