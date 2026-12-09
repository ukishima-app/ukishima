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
    private static let sizesKey = "ukishimaNotchOverviewSizes"

    /// The overview is a grid of two rows: a large item fills both, small
    /// ones take one row each, so two small ones stack in one column.
    enum Size: String, CaseIterable, Identifiable {
        case small, large
        var id: String { rawValue }
        var title: String { self == .small ? "Klein" : "Groß" }
    }

    /// Sizes by item id; an item without one is large.
    @Published private(set) var sizes: [String: String] {
        didSet { UserDefaults.standard.set(sizes, forKey: Self.sizesKey) }
    }

    func size(of id: String) -> Size { sizes[id].flatMap(Size.init(rawValue:)) ?? .large }

    func setSize(_ size: Size, of id: String) {
        sizes[id] = size == .large ? nil : size.rawValue
    }

    @Published private(set) var items: [String] {
        didSet { UserDefaults.standard.set(items, forKey: Self.key) }
    }

    private init() {
        sizes = UserDefaults.standard.dictionary(forKey: Self.sizesKey) as? [String: String] ?? [:]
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
        sizes[items[index]] = nil
        items.remove(at: index)
    }

    func remove(_ id: String) {
        guard let index = items.firstIndex(of: id) else { return }
        remove(at: index)
    }

    /// Moves `id` in front of `target`, or to the end without one.
    func move(_ id: String, before target: String?) {
        guard id != target, let from = items.firstIndex(of: id) else { return }
        var list = items
        list.remove(at: from)
        if let target, let to = list.firstIndex(of: target) {
            list.insert(id, at: to)
        } else {
            list.append(id)
        }
        items = list
    }

    func toggleSize(of id: String) {
        setSize(size(of: id) == .small ? .large : .small, of: id)
    }

    func move(_ index: Int, by step: Int) {
        let target = index + step
        guard items.indices.contains(index), items.indices.contains(target) else { return }
        items.swapAt(index, target)
    }
}
