// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Foundation

/// What the island's overview shows, in order: Ukishima's own cards
/// ("card.…"), any dock widget by its id and web widgets ("web.…").
@MainActor
final class UkishimaNotchOverview: ObservableObject {
    static let shared = UkishimaNotchOverview()

    struct Card {
        let id: String
        let title: String
        /// Width at the design height of 168 pt.
        let width: CGFloat
    }

    static let cards: [Card] = [
        Card(id: "card.music", title: "Musik", width: 340),
        Card(id: "card.weather", title: "Wetter", width: 160),
        Card(id: "card.month", title: "Monat", width: 190),
        Card(id: "card.agenda", title: "Kalender", width: 260),
    ]
    /// Cards and widgets share one height; the cards are drawn for this one.
    static let designHeight: CGFloat = 168

    private static let key = "ukishimaNotchOverview"

    @Published private(set) var items: [String] {
        didSet { UserDefaults.standard.set(items, forKey: Self.key) }
    }

    private init() {
        if let saved = UserDefaults.standard.stringArray(forKey: Self.key) {
            items = saved
        } else {
            // First start: the four cards, with installed web widgets after the
            // weather, where the overview used to show them.
            let web = UkishimaWidgetStore.shared.widgets.map { "web.\($0.id)" }
            items = ["card.music", "card.weather"] + web + ["card.month", "card.agenda"]
        }
    }

    static func card(_ id: String) -> Card? { cards.first { $0.id == id } }

    static func title(_ id: String) -> String {
        card(id)?.title ?? UkishimaWidgetCatalog.title(id)
    }

    func add(_ id: String) {
        guard !items.contains(id) else { return }
        items.append(id)
    }

    func remove(at index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
    }

    func move(_ index: Int, by step: Int) {
        let target = index + step
        guard items.indices.contains(index), items.indices.contains(target) else { return }
        items.swapAt(index, target)
    }
}
