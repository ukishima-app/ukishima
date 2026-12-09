// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

/// The support page: a star for Ukishima on GitHub first, then the Vorssaint
/// team, whose work Ukishima is built on.
struct UkishimaSupportPage: View {
    @Environment(\.openURL) private var openURL

    private static let donate = URL(string: "https://buymeacoffee.com/vorssaint")!
    private static let repository = URL(string: "https://github.com/vorssaint/vorssaint-utils")!

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                ZStack {
                    Circle()
                        .fill(Theme.spaceGradient)
                        .frame(width: 78, height: 78)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 29, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .accessibilityHidden(true)

                section(title: "Unterstütze Ukishima",
                        text: "Gefällt dir Ukishima? Ein Stern auf GitHub zeigt mir, dass die Arbeit ankommt, und hilft anderen, die App zu finden.") {
                    Button { openURL(AppInfo.repositoryURL) } label: {
                        Label("Ukishima auf GitHub einen Stern geben", systemImage: "star.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                Divider().frame(maxWidth: 460)

                section(title: "Unterstütze das Vorssaint-Team",
                        text: "Ukishima baut auf Vorssaint auf. Die Grundfunktionen und die Basis dieser App hat das Vorssaint-Team entwickelt, ohne sie gäbe es Ukishima nicht. Wenn dir die App hilft, unterstütze bitte auch die Menschen dahinter.") {
                    Button { openURL(Self.donate) } label: {
                        Label("Vorssaint über Buy Me a Coffee unterstützen", systemImage: "cup.and.saucer.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    // Quietly, as a footnote to the donation.
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "star")
                            .font(.system(size: 11))
                            .accessibilityHidden(true)
                        Text("Auch ein Stern für Vorssaint auf GitHub hilft dem Team.")
                        Link("Zu Vorssaint auf GitHub", destination: Self.repository)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }

                Text("Danke, dass du hier bist.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
        }
    }

    /// One main part of the page: headline, short text, its buttons.
    private func section<Actions: View>(title: String, text: String,
                                        @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 7) {
                Text(title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(text)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 460)
            }
            actions()
        }
    }
}
