// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

/// A blueprint widget from Ichiba, drawn natively: the first layout of its
/// blueprint.json that fits the dock, built from Ukishima's own building
/// blocks and filled with the data it names. A blueprint it cannot read falls
/// back to the built-in widget it replaces, so the dock never goes empty.
struct UkishimaBlueprintWidget: View {
    let widget: UkishimaWidget
    let dockID: String
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var weather = UkishimaWeather.shared
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockWidgetLook) private var look

    private var manifest: UkishimaWidgetManifest { widget.manifest }
    private var usesWeather: Bool { manifest.data?.contains("weather") ?? false }

    var body: some View {
        switch plan {
        case .native(let id):
            UkishimaBuiltInWidgetContent(id: id, vertical: vertical, width: width)
        case .blocks(let view):
            tile { view }
        case .unreadable:
            tile {
                Image(systemName: "questionmark.square.dashed")
                    .font(.system(size: icon * 0.3))
                    .foregroundStyle(DockMetrics.secondary)
            }
            .help("\(manifest.name) braucht ein neueres Ukishima")
        }
    }

    // MARK: Plan

    private enum Plan {
        case native(String)
        case blocks(AnyView)
        case unreadable
    }

    private var plan: Plan {
        guard let document = UkishimaBlueprints.document(of: widget),
              let layout = document.layouts.first(where: { matches($0["when"] as? [String: Any]) }),
              let view = layout["view"] as? [String: Any] else {
            return manifest.builtIn.map(Plan.native) ?? .unreadable
        }
        // A clock or the horizon is drawn by Ukishima as a whole.
        if let clock = view["clock"] as? [String: Any] { return .native(Self.clockID(clock, builtIn: manifest.builtIn)) }
        if view["sky"] != nil { return .native("weather.horizon") }
        // A widget Ukishima draws as a whole, with its own data: calendar, music, system.
        if let native = view["native"] as? String {
            return UkishimaBlueprints.nativeViews.contains(native) ? .native(native) : manifest.builtIn.map(Plan.native) ?? .unreadable
        }
        if usesWeather && weather.report == nil { return .blocks(AnyView(waiting)) }
        var budget = Self.nodeLimit
        do {
            let context = BlueprintContext(icon: icon, vertical: vertical, width: width, look: look,
                                           values: values(), item: nil)
            let parts = try build(view, context, depth: 0, budget: &budget)
            return .blocks(parts.count == 1 ? parts[0] : AnyView(HStack(spacing: 0) { ForEach(parts.indices, id: \.self) { parts[$0] } }))
        } catch {
            return manifest.builtIn.map(Plan.native) ?? .unreadable
        }
    }

    private static func clockID(_ clock: [String: Any], builtIn: String?) -> String {
        if let builtIn { return builtIn }
        switch (clock["face"] as? String, clock["dial"] as? String) {
        case ("flip", _): return "flipclock"
        case ("analog", "modern"): return "analogclock.modern"
        case ("analog", "classic"): return "analogclock.classic"
        case ("analog", _): return "analogclock"
        case ("minimal", _): return "clock.minimal"
        case ("matrix", _): return "clock.matrix"
        case ("segment", _): return "clock.segment"
        default: return "clock"
        }
    }

    private var waiting: some View {
        Image(systemName: weather.state == .loading || weather.state == .idle ? "cloud" : "exclamationmark.icloud")
            .font(.system(size: icon * 0.3))
            .foregroundStyle(DockMetrics.secondary)
    }

    // MARK: Tile

    private func tile<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let report = usesWeather ? weather.report : nil
        let tinted = (manifest.tintable ?? false) && (look.style.weatherTint ?? false)
        return DockTile(vertical: vertical, width: DockWidgetWidths.value(dockID, width, icon: icon),
                        verticalHeight: DockWidgetWidths.verticalHeight(dockID),
                        fill: tinted ? report.map { UkishimaWeatherCode.tint($0.code, day: $0.isDay) } : nil) {
            content()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .dockTooltip(manifest.tap == "forecast" ? "Vorhersage im Browser öffnen" : manifest.name)
        .onAppear { if usesWeather { weather.start() } }
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(manifest.name)
    }

    private func tap() {
        guard manifest.tap == "forecast" else { return }
        // Without a report yet, a click loads again instead.
        if weather.report == nil { Task { await weather.load() } } else { weather.openForecast() }
    }

    private var help: String {
        guard usesWeather else { return manifest.name }
        if case .failed(let reason) = weather.state, weather.report == nil { return "Wetter nicht verfügbar: \(reason)" }
        guard let report = weather.report else { return "Wetter wird geladen …" }
        return "\(report.place), Stand \(DockFormat.time.string(from: report.loaded)). Daten: \(weather.source)"
    }

    // MARK: Layouts

    private func matches(_ when: [String: Any]?) -> Bool {
        Self.matches(when, vertical: vertical, width: width, icon: icon)
    }

    /// Every condition must hold. Unknown conditions never match, so an
    /// older Ukishima skips a layout it does not understand.
    static func matches(_ when: [String: Any]?, vertical: Bool, width: UkishimaDockWidth, icon: CGFloat) -> Bool {
        guard let when else { return true }
        for (key, value) in when {
            switch key {
            case "vertical":
                guard (value as? Bool) == vertical else { return false }
            case "width":
                let list = value as? [String] ?? [(value as? String) ?? ""]
                guard list.contains(width.rawValue) else { return false }
            case "density":
                let list = value as? [String] ?? [(value as? String) ?? ""]
                guard list.contains(where: { densityMatches($0, icon: icon) }) else { return false }
            default:
                return false
            }
        }
        return true
    }

    private static func densityMatches(_ name: String, icon: CGFloat) -> Bool {
        let orMore = name.hasSuffix("+")
        let order: [String: DockDensity] = ["compact": .compact, "regular": .regular, "roomy": .roomy, "large": .large]
        guard let wanted = order[orMore ? String(name.dropLast()) : name] else { return false }
        let actual = DockDensity(icon)
        return orMore ? actual >= wanted : actual == wanted
    }

    // MARK: Data

    private func values() -> [String: Any] {
        guard usesWeather, let r = weather.report else { return [:] }
        var w: [String: Any] = [
            "place": r.place, "temperature": r.temperature, "feelsLike": r.feelsLike,
            "humidity": r.humidity, "wind": r.wind, "high": r.high, "low": r.low,
            "text": UkishimaWeatherCode.text(r.code),
            "symbol": UkishimaWeatherCode.symbol(r.code, day: r.isDay),
            "daylight": r.isDay ? "Tag" : "Nacht",
            "hours": r.hours.map { hour -> [String: Any] in
                ["time": hour.time, "temperature": hour.temperature,
                 "symbol": UkishimaWeatherCode.symbol(hour.code, day: hour.isDay)]
            },
        ]
        if let sunrise = r.sunrise { w["sunrise"] = sunrise }
        if let sunset = r.sunset { w["sunset"] = sunset }
        if let chance = r.rainChance { w["rainChance"] = chance }
        return ["weather": w]
    }

    // MARK: Building blocks

    /// Limits, so a broken blueprint cannot freeze the dock.
    private static let nodeLimit = 400
    private static let depthLimit = 12

    private struct Unreadable: Error {}

    /// One block as views: most give one, a repeat gives one per item, an if
    /// without a fitting branch gives none. Rows and columns lay them out side by side.
    private func build(_ node: [String: Any], _ c: BlueprintContext, depth: Int, budget: inout Int) throws -> [AnyView] {
        budget -= 1
        guard budget >= 0, depth <= Self.depthLimit else { throw Unreadable() }
        let view: AnyView
        if let children = node["row"] as? [[String: Any]] {
            let items = try children.flatMap { try build($0, c, depth: depth + 1, budget: &budget) }
            let aligns: [String: VerticalAlignment] = ["top": .top, "bottom": .bottom]
            let align = aligns[node["align"] as? String ?? ""] ?? .center
            var row = AnyView(HStack(alignment: align, spacing: c.icon * c.number(node["spacing"], 0)) {
                ForEach(items.indices, id: \.self) { items[$0] }
            })
            if let padding = node["padding"] {
                let amount = (padding as? String) == "inset" ? DockMetrics.inset(c.icon) : c.icon * c.number(padding, 0)
                row = AnyView(row.padding(.horizontal, amount))
            }
            view = row
        } else if let children = node["column"] as? [[String: Any]] {
            let items = try children.flatMap { try build($0, c, depth: depth + 1, budget: &budget) }
            let aligns: [String: HorizontalAlignment] = ["leading": .leading, "trailing": .trailing]
            let align = aligns[node["align"] as? String ?? ""] ?? .center
            view = AnyView(VStack(alignment: align, spacing: c.icon * c.number(node["spacing"], 0)) {
                ForEach(items.indices, id: \.self) { items[$0] }
            })
        } else if let template = node["text"] as? String {
            let text = c.resolve(template)
            if text.isEmpty { return [] }
            view = AnyView(
                Text(text)
                    .font(c.font(node))
                    .foregroundStyle(c.color(node["color"] as? String))
                    .lineLimit(1)
            )
        } else if let template = node["symbol"] as? String {
            let name = c.resolve(template)
            if name.isEmpty { return [] }
            view = AnyView(
                c.symbol(name, color: node["color"] as? String ?? "auto")
                    .font(.system(size: c.size(node, fallback: 0.3)))
            )
        } else if let figure = node["figure"] as? [String: Any] {
            let symbol = c.resolve(figure["symbol"] as? String ?? "")
            let value = c.resolve(figure["value"] as? String ?? "")
            view = AnyView(VStack(spacing: c.icon * 0.05) {
                if !symbol.isEmpty {
                    Image(systemName: symbol)
                        .font(.system(size: max(10, c.icon * 0.18)))
                        .foregroundStyle(c.look.symbolColor(DockMetrics.secondary))
                }
                Text(value.isEmpty ? "–" : value)
                    .font(.system(size: max(11, c.icon * 0.2), weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }.frame(maxWidth: .infinity))
        } else if node["spacer"] != nil {
            view = AnyView(Spacer(minLength: 0))
        } else if node["divider"] != nil {
            view = AnyView(Capsule().fill(DockMetrics.ink.opacity(0.15)).frame(width: 1, height: c.icon * 0.5))
        } else if let spec = node["repeat"] as? [String: Any] {
            let list = c.lookup(spec["items"] as? String ?? "") as? [[String: Any]] ?? []
            let count = min(12, c.count(spec["count"]))
            guard let item = spec["item"] as? [String: Any] else { throw Unreadable() }
            return try list.prefix(count).flatMap { entry -> [AnyView] in
                var inner = c
                inner.item = entry
                return try build(item, inner, depth: depth + 1, budget: &budget)
            }
        } else if node.keys.contains("if") {
            let holds: Bool
            if let when = node["if"] as? [String: Any] {
                holds = Self.matches(when, vertical: c.vertical, width: c.width, icon: c.icon)
            } else {
                holds = !c.resolve(node["if"] as? String ?? "").isEmpty
            }
            guard let branch = (holds ? node["then"] : node["else"]) as? [String: Any] else { return [] }
            return try build(branch, c, depth: depth + 1, budget: &budget)
        } else {
            // A building block this Ukishima does not know yet.
            throw Unreadable()
        }
        return [(node["frame"] as? String) == "fill" ? AnyView(view.frame(maxWidth: .infinity)) : view]
    }
}

/// What a building block needs to know while it is drawn.
private struct BlueprintContext {
    let icon: CGFloat
    let vertical: Bool
    let width: UkishimaDockWidth
    let look: DockWidgetLook
    let values: [String: Any]
    var item: [String: Any]?

    func number(_ value: Any?, _ fallback: Double) -> CGFloat {
        CGFloat((value as? NSNumber)?.doubleValue ?? fallback)
    }

    func size(_ node: [String: Any], fallback: Double) -> CGFloat {
        max(number(node["min"], 0), icon * number(node["size"], fallback))
    }

    func font(_ node: [String: Any]) -> Font {
        let weights: [String: Font.Weight] = ["regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold]
        let font = Font.system(size: size(node, fallback: 0.17), weight: weights[node["weight"] as? String ?? ""] ?? .regular)
        return (node["digits"] as? Bool) == true ? font.monospacedDigit() : font
    }

    func color(_ name: String?) -> Color {
        switch name {
        case "secondary": return DockMetrics.secondary
        case "accent": return look.accent
        default: return DockMetrics.ink
        }
    }

    @ViewBuilder func symbol(_ name: String, color: String) -> some View {
        switch color {
        case "secondary":
            Image(systemName: name).symbolRenderingMode(.monochrome).foregroundStyle(look.symbolColor(DockMetrics.secondary))
        case "accent":
            Image(systemName: name).symbolRenderingMode(.monochrome).foregroundStyle(look.accent)
        default:
            if look.colorfulSymbols {
                Image(systemName: name).symbolRenderingMode(.multicolor)
            } else {
                Image(systemName: name).symbolRenderingMode(.monochrome).foregroundStyle(look.symbolColor(DockMetrics.ink))
            }
        }
    }

    /// A number, or one per width ({"normal": 3, "wide": 5}); a missing width takes normal.
    func count(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        guard let perWidth = value as? [String: Any] else { return 0 }
        let chosen = perWidth[width.rawValue] ?? perWidth["normal"] ?? perWidth.values.first
        return (chosen as? NSNumber)?.intValue ?? 0
    }

    /// "weather.temperature" or "item.time".
    func lookup(_ path: String) -> Any? {
        let parts = path.split(separator: ".").map(String.init)
        guard let first = parts.first else { return nil }
        var current: Any? = first == "item" ? item : values[first]
        for part in parts.dropFirst() { current = (current as? [String: Any])?[part] }
        return current
    }

    /// Fills "{weather.temperature|deg}" and the like; unknown values stay empty.
    func resolve(_ template: String) -> String {
        var result = ""
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            result += rest[..<open]
            let inner = rest[rest.index(after: open)..<close]
            let parts = inner.split(separator: "|", maxSplits: 1).map(String.init)
            if let value = lookup(parts.first ?? "") {
                let text = format(value, parts.count > 1 ? parts[1] : nil)
                if text.isEmpty { return "" }
                result += text
            } else {
                return ""
            }
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    private func format(_ value: Any, _ style: String?) -> String {
        if let date = value as? Date {
            return style == "hour" ? DockFormat.hour.string(from: date) : DockFormat.time.string(from: date)
        }
        if let number = (value as? NSNumber)?.doubleValue ?? (value as? Double) {
            let whole = Int(number.rounded())
            switch style {
            case "deg": return UkishimaWeatherCode.degrees(number)
            case "percent": return "\(whole) %"
            case "kmh": return "\(whole) km/h"
            default: return "\(whole)"
            }
        }
        return value as? String ?? ""
    }
}
