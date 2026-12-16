// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

// MARK: - Shared

/// Every weather widget: the tile, the data, and a quiet line while it loads.
private struct DockWeatherTile<Content: View>: View {
    let id: String
    let vertical: Bool
    let width: UkishimaDockWidth
    var tintable = false
    @ViewBuilder let content: (UkishimaWeather.Report) -> Content
    @ObservedObject private var weather = UkishimaWeather.shared
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let report = weather.report
        let tinted = tintable && (look.style.weatherTint ?? false)
        DockTile(vertical: vertical, width: DockWidgetWidths.value(id, width, icon: icon),
                 verticalHeight: DockWidgetWidths.verticalHeight(id),
                 fill: tinted ? report.map { UkishimaWeatherCode.tint($0.code, day: $0.isDay) } : nil) {
            if let report {
                content(report)
            } else {
                Image(systemName: weather.state == .loading || weather.state == .idle ? "cloud" : "exclamationmark.icloud")
                    .font(.system(size: icon * 0.3))
                    .foregroundStyle(DockMetrics.secondary)
            }
        }
        .onAppear { weather.start() }
        .help(help(report))
        .accessibilityElement(children: .combine)
    }

    private func help(_ report: UkishimaWeather.Report?) -> String {
        if case .failed(let reason) = weather.state, report == nil { return "Wetter nicht verfügbar: \(reason)" }
        guard let report else { return "Wetter wird geladen …" }
        return "\(report.place), Stand \(DockFormat.time.string(from: report.loaded)). Daten: \(weather.source)"
    }
}

/// The weather symbol in its own colours.
private struct DockWeatherSymbol: View {
    let code: Int
    let day: Bool
    let size: CGFloat

    var body: some View {
        DockSymbol(name: UkishimaWeatherCode.symbol(code, day: day))
            .font(.system(size: size))
            .accessibilityLabel(UkishimaWeatherCode.text(code))
    }
}

/// A symbol in its own colours, the accent or the text colour, as the widget's style says.
private struct DockSymbol: View {
    let name: String
    @Environment(\.dockWidgetLook) private var look

    var body: some View {
        if look.colorfulSymbols {
            Image(systemName: name).symbolRenderingMode(.multicolor)
        } else {
            Image(systemName: name).symbolRenderingMode(.monochrome).foregroundStyle(look.symbolColor(DockMetrics.ink))
        }
    }
}

/// Place, temperature, today's high and low.
private struct DockWeatherNow: View {
    let report: UkishimaWeather.Report
    let icon: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if DockDensity(icon) >= .regular {
                Text(report.place)
                    .font(.system(size: max(10, icon * 0.15), weight: .semibold))
                    .lineLimit(1)
            }
            Text(UkishimaWeatherCode.degrees(report.temperature))
                .font(.system(size: icon * 0.4, weight: .semibold).monospacedDigit())
            if DockDensity(icon) >= .regular {
                Text("↑\(UkishimaWeatherCode.degrees(report.high)) ↓\(UkishimaWeatherCode.degrees(report.low))")
                    .font(.system(size: max(9, icon * 0.13), weight: .medium).monospacedDigit())
                    .foregroundStyle(DockMetrics.secondary)
            }
        }
        .fixedSize()
    }
}

/// A thin line between the current weather and the details beside it.
private struct DockWeatherDivider: View {
    let icon: CGFloat
    var body: some View { Capsule().fill(DockMetrics.ink.opacity(0.15)).frame(width: 1, height: icon * 0.5) }
}

/// A small figure: a symbol over a value.
private struct DockWeatherFigure: View {
    let symbol: String
    let value: String
    let icon: CGFloat
    @Environment(\.dockWidgetLook) private var look

    var body: some View {
        VStack(spacing: icon * 0.05) {
            Image(systemName: symbol)
                .font(.system(size: max(10, icon * 0.18)))
                .foregroundStyle(look.symbolColor(DockMetrics.secondary))
            Text(value)
                .font(.system(size: max(11, icon * 0.2), weight: .semibold).monospacedDigit())
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Wetter

/// Narrow: symbol and temperature. Normal: place, temperature, high and low beside the symbol. Wide: and the conditions in words.
struct UkishimaDockWeather: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        DockWeatherTile(id: "weather", vertical: vertical, width: width, tintable: true) { report in
            if vertical || width == .narrow {
                let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: icon * 0.1))
                layout {
                    DockWeatherSymbol(code: report.code, day: report.isDay, size: icon * 0.3)
                    Text(UkishimaWeatherCode.degrees(report.temperature))
                        .font(.system(size: icon * (vertical ? 0.26 : 0.34), weight: .semibold).monospacedDigit())
                }
            } else {
                HStack(spacing: icon * 0.16) {
                    DockWeatherNow(report: report, icon: icon)
                    if width == .wide {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(UkishimaWeatherCode.text(report.code)).fontWeight(.semibold)
                            Text("Gefühlt \(UkishimaWeatherCode.degrees(report.feelsLike))")
                                .foregroundStyle(DockMetrics.secondary)
                        }
                        .font(.system(size: max(11, icon * 0.17)))
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    DockWeatherSymbol(code: report.code, day: report.isDay, size: icon * 0.42)
                }
                .padding(.horizontal, DockMetrics.inset(icon))
            }
        }
    }
}

// MARK: - Vorhersage

/// The weather now and the coming hours; wider shows more hours.
struct UkishimaDockWeatherForecast: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        DockWeatherTile(id: "weather.forecast", vertical: vertical, width: width, tintable: true) { report in
            // Small docks have no room for three lines per hour: two lines, and one hour less.
            let compact = DockDensity(icon) == .compact
            let count = vertical ? 2 : width == .narrow ? 3 : width == .normal ? (compact ? 3 : 4) : (compact ? 5 : 6)
            let hours = Array(report.hours.prefix(count))
            let layout = vertical ? AnyLayout(VStackLayout(spacing: icon * 0.08)) : AnyLayout(HStackLayout(spacing: icon * 0.14))
            layout {
                if !vertical, width != .narrow {
                    DockWeatherNow(report: report, icon: icon)
                    DockWeatherDivider(icon: icon)
                }
                ForEach(hours) { hour in
                    if compact && !vertical {
                        VStack(spacing: 1) {
                            Text(hour.time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted))))
                                .font(.system(size: 9, weight: .medium).monospacedDigit())
                                .foregroundStyle(DockMetrics.secondary)
                            HStack(spacing: 2) {
                                DockWeatherSymbol(code: hour.code, day: hour.isDay, size: 11)
                                Text(UkishimaWeatherCode.degrees(hour.temperature))
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            }
                            .fixedSize()
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                    VStack(spacing: icon * 0.04) {
                        Text(DockDensity(icon) >= .roomy ? hour.time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)))
                             : DockFormat.hour.string(from: hour.time))
                            .font(.system(size: max(9, icon * 0.13), weight: .medium))
                            .foregroundStyle(DockMetrics.secondary)
                        DockWeatherSymbol(code: hour.code, day: hour.isDay, size: max(11, icon * 0.2))
                        Text(UkishimaWeatherCode.degrees(hour.temperature))
                            .font(.system(size: max(11, icon * 0.17), weight: .semibold).monospacedDigit())
                    }
                    .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, vertical ? 0 : DockMetrics.inset(icon))
        }
    }
}

// MARK: - Details

/// The weather now with how it feels, the humidity and the wind.
struct UkishimaDockWeatherDetails: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        DockWeatherTile(id: "weather.details", vertical: vertical, width: width) { report in
            let layout = vertical ? AnyLayout(VStackLayout(spacing: icon * 0.08)) : AnyLayout(HStackLayout(spacing: icon * 0.14))
            layout {
                if !vertical, width != .narrow {
                    DockWeatherNow(report: report, icon: icon)
                    DockWeatherDivider(icon: icon)
                }
                DockWeatherFigure(symbol: "thermometer.medium", value: UkishimaWeatherCode.degrees(report.feelsLike), icon: icon)
                DockWeatherFigure(symbol: "humidity", value: "\(Int(report.humidity.rounded())) %", icon: icon)
                DockWeatherFigure(symbol: "wind", value: "\(Int(report.wind.rounded())) km/h", icon: icon)
            }
            .padding(.horizontal, vertical ? 0 : DockMetrics.inset(icon))
        }
    }
}

// MARK: - Sonne und Regen

/// The weather now with sunrise, sunset and the chance of rain today.
struct UkishimaDockWeatherSun: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        DockWeatherTile(id: "weather.sun", vertical: vertical, width: width) { report in
            let layout = vertical ? AnyLayout(VStackLayout(spacing: icon * 0.08)) : AnyLayout(HStackLayout(spacing: icon * 0.14))
            layout {
                if !vertical, width != .narrow {
                    DockWeatherNow(report: report, icon: icon)
                    DockWeatherDivider(icon: icon)
                }
                VStack(alignment: .leading, spacing: icon * 0.06) {
                    sunLine("sunrise.fill", report.sunrise)
                    sunLine("sunset.fill", report.sunset)
                }
                .font(.system(size: max(11, icon * 0.17), weight: .semibold).monospacedDigit())
                .frame(maxWidth: .infinity)
                if let chance = report.rainChance {
                    DockWeatherFigure(symbol: "cloud.rain", value: "\(Int(chance.rounded())) %", icon: icon)
                }
            }
            .padding(.horizontal, vertical ? 0 : DockMetrics.inset(icon))
        }
    }

    private func sunLine(_ symbol: String, _ time: Date?) -> some View {
        HStack(spacing: 6) {
            DockSymbol(name: symbol)
            Text(time.map { DockFormat.time.string(from: $0) } ?? "–")
        }
    }
}

// MARK: - Horizont

/// The sky of the moment: light by day, dusk at the edges of the day, night
/// after sunset, with the sun on its arc where it stands now.
struct UkishimaDockWeatherHorizon: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        DockWeatherTile(id: "weather.horizon", vertical: vertical, width: width) { report in
            TimelineView(.everyMinute) { context in
                let progress = dayProgress(report, now: context.date)
                ZStack(alignment: .topLeading) {
                    sky(progress)
                    Canvas { canvas, size in
                        // The ground, a wide curve; the sun or moon rises over it from left to right.
                        let ground = Path(ellipseIn: CGRect(x: -size.width * 0.2, y: size.height * 0.72,
                                                            width: size.width * 1.4, height: size.height * 0.9))
                        let along = progress ?? 0.5
                        let x = size.width * (0.1 + 0.8 * along)
                        let lift = sin(along * .pi)
                        let y = size.height * (0.86 - 0.5 * lift)
                        let radius = size.height * 0.14
                        let body = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                        canvas.fill(body, with: .color(progress == nil ? Color(white: 0.9) : Color(red: 1, green: 0.62, blue: 0.25)))
                        canvas.fill(ground, with: .color(.black.opacity(0.55)))
                    }
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(progress == nil ? "Nacht" : "Tag")
                                .font(.system(size: max(11, icon * 0.18), weight: .semibold))
                            if DockDensity(icon) >= .regular {
                                Text(UkishimaWeatherCode.text(report.code))
                                    .font(.system(size: max(9, icon * 0.13), weight: .medium))
                                    .foregroundStyle(DockMetrics.ink.opacity(0.85))
                            }
                        }
                        Spacer(minLength: 4)
                        Text(UkishimaWeatherCode.degrees(report.temperature))
                            .font(.system(size: icon * 0.3, weight: .semibold).monospacedDigit())
                    }
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .padding(DockMetrics.inset(icon) * 0.8)
                }
            }
        }
    }

    /// 0 at sunrise, 1 at sunset; nil at night.
    private func dayProgress(_ report: UkishimaWeather.Report, now: Date) -> Double? {
        guard let rise = report.sunrise, let fall = report.sunset, now > rise, now < fall else { return nil }
        return now.timeIntervalSince(rise) / fall.timeIntervalSince(rise)
    }

    private func sky(_ progress: Double?) -> LinearGradient {
        guard let progress else {
            return LinearGradient(colors: [Color(red: 0.05, green: 0.07, blue: 0.2), Color(red: 0.13, green: 0.16, blue: 0.33)],
                                  startPoint: .top, endPoint: .bottom)
        }
        let dusk = min(progress, 1 - progress) < 0.12
        return dusk
            ? LinearGradient(colors: [Color(red: 0.25, green: 0.25, blue: 0.5), Color(red: 0.75, green: 0.42, blue: 0.3)],
                             startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color(red: 0.16, green: 0.38, blue: 0.7), Color(red: 0.36, green: 0.56, blue: 0.82)],
                             startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Small squares

/// One value on a square tile: temperature, conditions, wind or humidity.
struct UkishimaDockWeatherSquare: View {
    let id: String
    let vertical: Bool
    @Environment(\.dockIcon) private var icon

    var body: some View {
        DockWeatherTile(id: id, vertical: vertical, width: .normal) { report in
            switch id {
            case "weather.temp":
                Text(UkishimaWeatherCode.degrees(report.temperature))
                    .font(.system(size: icon * 0.34, weight: .semibold).monospacedDigit())
            case "weather.symbol":
                DockWeatherSymbol(code: report.code, day: report.isDay, size: icon * 0.46)
            case "weather.wind":
                DockWeatherFigure(symbol: "wind", value: "\(Int(report.wind.rounded()))", icon: icon)
                    .accessibilityLabel("Wind \(Int(report.wind.rounded())) Kilometer pro Stunde")
            default:
                DockWeatherFigure(symbol: "humidity", value: "\(Int(report.humidity.rounded())) %", icon: icon)
            }
        }
    }
}

// MARK: - Place

/// Where the weather is for, shared by every weather widget.
struct UkishimaWeatherPlaceField: View {
    @ObservedObject private var weather = UkishimaWeather.shared
    @State private var text = ""

    var body: some View {
        SettingsRow(symbol: "mappin.and.ellipse", title: "Ort", caption: caption) {
            TextField("Ort", text: $text, prompt: Text("z. B. Dresden"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
                .onSubmit { commit() }
        }
        .onAppear { text = weather.place }
        .onDisappear { commit() }
    }

    private var caption: String {
        if case .failed(let reason) = weather.state { return reason }
        if let report = weather.report { return "Gilt für alle Wetter-Widgets. Gerade: \(report.place)." }
        return "Gilt für alle Wetter-Widgets. Für Orte in Deutschland kommen die Daten vom Deutschen Wetterdienst (über Bright Sky), sonst von Open-Meteo."
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, trimmed != weather.place { weather.place = trimmed }
    }
}
