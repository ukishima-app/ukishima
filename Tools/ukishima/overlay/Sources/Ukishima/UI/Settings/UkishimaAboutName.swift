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
        UkishimaOriginSection()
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

/// Where Ukishima comes from: a fork of Vorssaint, under the same license.
struct UkishimaOriginSection: View {
    private static let upstream = URL(string: "https://github.com/vorssaint/vorssaint-utils")!
    private static let license = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!

    var body: some View {
        Section("Herkunft") {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ukishima ist ein Fork von Vorssaint").font(.headline)
                Text("Die Grundfunktionen und die Basis der App stammen aus Vorssaint (© 2026 Vorssaint): das Panel in der Menüleiste, die Dynamic Island, die Werkzeuge für Fenster, Bildschirm und Ton und die Systemanzeigen. Ukishima ergänzt das eigene Dock, die Widgets, das Ichiba und die Einführung. Beide stehen unter der GNU General Public License, Version 3 oder später.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
            HStack(spacing: 16) {
                Link("Vorssaint auf GitHub", destination: Self.upstream)
                Link("Lizenz (GPL-3.0)", destination: Self.license)
            }
        }
    }
}
