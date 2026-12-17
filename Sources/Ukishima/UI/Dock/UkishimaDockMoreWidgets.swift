// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

// MARK: - Clocks

/// Hours and minutes on two dark cards, split across the middle like a flip clock.
struct UkishimaDockFlipClock: View {
    @Environment(\.dockWidgetLook) private var look
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let hour = DockFormat.hour.string(from: now), minute = DockFormat.minute.string(from: now)
            DockTile(vertical: vertical, width: DockWidgetWidths.value("flipclock", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("flipclock"), fill: .clear) {
                let layout = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                layout {
                    card(hour)
                    card(minute)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hour):\(minute) Uhr")
        }
    }

    private func card(_ digits: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: icon * 0.2, style: .continuous).fill(look.background)
            Text(digits)
                .font(.system(size: icon * 0.56, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(look.background.ukishimaLuminance > 0.18 ? Color(white: 0.08) : Color.white)
            Rectangle().fill(Color.black.opacity(0.55)).frame(height: max(1, icon * 0.025))
        }
    }
}

/// A round clock face with hour, minute and a red second hand.
struct UkishimaDockAnalogClock: View {
    @Environment(\.dockWidgetLook) private var look
    let vertical: Bool
    @Environment(\.dockIcon) private var icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: context.date)
            let second = Double(parts.second ?? 0)
            let minute = Double(parts.minute ?? 0) + second / 60
            let hour = Double((parts.hour ?? 0) % 12) + minute / 60
            DockTile(vertical: vertical, width: icon, fill: .clear) {
                let dial = look.style.dialStyle ?? "minimal"
                // Modern is always dark, classic always light; minimal follows the option.
                let light = dial == "classic" || (dial == "minimal" && (look.style.lightFace ?? true))
                let faceColor = light ? Color(white: 0.96) : (dial == "modern" && look.style.background == nil ? Color(white: 0.12) : look.background)
                let ink: Color = light ? .black : .white
                ZStack {
                    DockClockDial(style: dial, size: icon * 0.92, light: light, face: faceColor, ink: ink)
                    hand(length: 0.24, width: 0.05, angle: hour * 30, color: ink)
                    hand(length: 0.34, width: 0.035, angle: minute * 6, color: ink)
                    if !reduceMotion {
                        hand(length: 0.36, width: 0.015, angle: second * 6, color: look.accent)
                    }
                    Circle().fill(ink).frame(width: icon * 0.06)
                }
                .padding(icon * 0.04)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(DockFormat.time.string(from: context.date) + " Uhr")
        }
    }

    private func hand(length: CGFloat, width: CGFloat, angle: Double, color: Color) -> some View {
        Capsule().fill(color)
            .frame(width: max(1, icon * width), height: icon * length)
            .offset(y: -icon * length / 2)
            .rotationEffect(.degrees(angle))
    }
}

// MARK: - Calendar

/// The week with today marked, and the next events beside it.
struct UkishimaDockWeekAgenda: View {
    @Environment(\.dockWidgetLook) private var look
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var calendar = NotchCalendarService.shared
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockEdge) private var edge

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let groups = NotchCalendarSupport.isEnabled() ? UkishimaDockAgendaList.groups(calendar.events, now: now) : []
            let events = groups.flatMap(\.events)
            let rows = DockDensity(icon).rows
            DockTile(vertical: vertical, width: DockWidgetWidths.value("month", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("month")) {
                if vertical {
                    week(now, busy: Set(groups.map(\.day)), compact: true)
                } else if DockWidgetWidths.stacks("month", width, icon: icon) {
                    // Two rows: the week, then the next events under it.
                    VStack(alignment: .leading, spacing: icon * 0.06) {
                        week(now, busy: Set(groups.map(\.day)), compact: false, scale: 0.72, spread: true)
                        // The week takes about half the height; what is left holds one or two events.
                        ForEach(events.prefix(max(1, DockDensity(icon).rows - 2))) { event in
                            HStack(spacing: 6) {
                                Capsule().fill(look.readable(DockCalendar.color(event)))
                                    .frame(width: 2.5, height: icon * 0.14)
                                Text(event.title.isEmpty ? "Ohne Titel" : event.title).fontWeight(.semibold)
                                Spacer(minLength: 4)
                                Text(event.allDay ? "Ganztägig" : DockFormat.time.string(from: event.start))
                                    .foregroundStyle(DockMetrics.secondary)
                            }
                            .font(.system(size: max(11, icon * 0.14)))
                            .lineLimit(1)
                        }
                    }
                    .padding(DockMetrics.inset(icon))
                    .frame(maxHeight: .infinity)
                } else {
                    // Narrow: the week on its own, across the tile. Otherwise the week and the next events beside it.
                    HStack(spacing: icon * 0.18) {
                        week(now, busy: Set(groups.map(\.day)), compact: false, spread: width == .narrow)
                        if width != .narrow {
                            VStack(alignment: .leading, spacing: 2) {
                                if events.isEmpty {
                                    Text("Keine Termine").foregroundStyle(DockMetrics.secondary)
                                } else {
                                    ForEach(events.prefix(rows)) { event in
                                        HStack(spacing: 6) {
                                            Capsule().fill(look.readable(DockCalendar.color(event)))
                                                .frame(width: 2.5, height: icon * 0.2)
                                            Text(event.title.isEmpty ? "Ohne Titel" : event.title)
                                                .fontWeight(.semibold)
                                            Spacer(minLength: 4)
                                            Text(event.allDay ? "Ganztägig"
                                                 : DockDensity(icon) == .large
                                                    ? DockFormat.time.string(from: event.start) + "–" + DockFormat.time.string(from: event.end)
                                                    : DockFormat.time.string(from: event.start))
                                                .foregroundStyle(DockMetrics.secondary)
                                        }
                                    }
                                }
                            }
                            .font(.system(size: max(11, icon * 0.19)))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, DockMetrics.inset(icon))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { UkishimaDockPopup.shared.toggle("agenda", edge: edge) { UkishimaDockAgendaList() } }
            .help("Alle Termine anzeigen")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }

    /// Seven days from Monday, initials over dates; today in red, a dot under busy days.
    private func week(_ now: Date, busy: Set<Date>, compact: Bool, scale: CGFloat = 1, spread: Bool = false) -> some View {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let shown = compact ? days.filter { calendar.isDate($0, inSameDayAs: now) } : days
        let icon = self.icon * scale
        let size = icon * 0.3
        return HStack(spacing: compact ? 0 : 2) {
            ForEach(shown, id: \.self) { day in
                let today = calendar.isDate(day, inSameDayAs: now)
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: max(9, icon * 0.15), weight: .semibold))
                        .foregroundStyle(today ? look.accent : DockMetrics.secondary)
                    // Two digits must always fit: the circle grows with the date, never cuts it.
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: max(11, icon * (compact ? 0.36 : 0.2)), weight: .semibold).monospacedDigit())
                        .foregroundStyle(today && !compact ? look.onAccent : DockMetrics.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, compact ? 0 : 2)
                        .frame(minWidth: compact ? nil : size, minHeight: compact ? nil : size)
                        .background(Capsule().fill(today && !compact ? look.accent : .clear))
                    Circle().fill(DockMetrics.ink.opacity(busy.contains(calendar.startOfDay(for: day)) ? 0.7 : 0))
                        .frame(width: 3, height: 3)
                }
                .frame(maxWidth: spread ? .infinity : nil)
            }
        }
        .frame(maxWidth: spread ? .infinity : nil)
        .accessibilityHidden(true)
    }
}

/// The year as dots, one per day, with the days left.
struct UkishimaDockYearProgress: View {
    @Environment(\.dockWidgetLook) private var look
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockIcon) private var icon

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let now = context.date
            let year = calendar.component(.year, from: now)
            let days = calendar.range(of: .day, in: .year, for: now)?.count ?? 365
            let passed = (calendar.ordinality(of: .day, in: .year, for: now) ?? 1) - 1
            DockTile(vertical: vertical, width: DockWidgetWidths.value("year", width, icon: icon)) {
                VStack(alignment: .leading, spacing: icon * 0.08) {
                    Canvas { context, size in
                        let rows = 7
                        let columns = Int(ceil(Double(days) / Double(rows)))
                        let step = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
                        let dot = step * 0.62
                        for index in 0..<days {
                            let column = index / rows, row = index % rows
                            let rect = CGRect(x: CGFloat(column) * step, y: CGFloat(row) * step, width: dot, height: dot)
                            let shade = index < passed ? 0.85 : index == passed ? 1 : 0.22
                            context.fill(Path(ellipseIn: rect),
                                         with: .color(index == passed ? look.accent : DockMetrics.ink.opacity(shade)))
                        }
                    }
                    .frame(height: icon * 0.46)
                    HStack {
                        Text(String(year))
                        if DockDensity(icon) >= .roomy {
                            Text("\(Int(Double(passed + 1) / Double(days) * 100)) %")
                        }
                        Spacer()
                        Text("noch \(days - passed - 1) Tage")
                    }
                    .font(.system(size: max(10, icon * 0.17), weight: .medium, design: .monospaced))
                    .foregroundStyle(DockMetrics.secondary)
                }
                .padding(DockMetrics.inset(icon))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(year), noch \(days - passed - 1) Tage")
        }
    }
}

// MARK: - System

/// Colours for the system widgets' marks.
private enum MetricTint {
    static let cpu = Color(red: 0.35, green: 0.72, blue: 1)
    static let ram = Color(red: 1, green: 0.66, blue: 0.3)
    static let battery = Color(red: 0.36, green: 0.86, blue: 0.5)
    static let down = Color(red: 0.35, green: 0.72, blue: 1)
    static let up = Color(red: 0.36, green: 0.86, blue: 0.5)
}

/// Keeps the system metrics running while a system widget shows.
private struct MetricsUser: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { UkishimaSystemMetrics.shared.retain() }
            .onDisappear { UkishimaSystemMetrics.shared.release() }
    }
}

/// CPU, memory or battery as a ring with the percentage inside.
struct UkishimaDockRing: View {
    @Environment(\.dockWidgetLook) private var look
    let kind: String
    let vertical: Bool
    @ObservedObject private var metrics = UkishimaSystemMetrics.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let (value, tint, symbol, name): (Double, Color, String, String) = {
            switch kind {
            case "ram": return (metrics.memory, look.readable(look.customAccent ?? MetricTint.ram), "memorychip", "Arbeitsspeicher")
            case "battery": return (metrics.battery ?? 0, look.readable(look.customAccent ?? MetricTint.battery),
                                    metrics.charging ? "bolt.fill" : "battery.100", "Akku")
            default: return (metrics.cpu, look.readable(look.customAccent ?? MetricTint.cpu), "cpu", "CPU")
            }
        }()
        DockTile(vertical: vertical, width: icon) {
            ZStack {
                Circle().stroke(DockMetrics.ink.opacity(0.14), lineWidth: icon * 0.07)
                Circle().trim(from: 0, to: value)
                    .stroke(tint, style: StrokeStyle(lineWidth: icon * 0.07, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: value)
                VStack(spacing: 0) {
                    Image(systemName: symbol).font(.system(size: icon * 0.14, weight: .semibold)).foregroundStyle(look.symbolColor(tint))
                    // The percent sign smaller, and the line shrinks a little if it must:
                    // "100%" fits inside the ring like "14%".
                    Group {
                        if kind == "battery" && metrics.battery == nil {
                            Text("–").font(.system(size: icon * 0.2, weight: .bold))
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                Text("\(Int((value * 100).rounded()))")
                                    .font(.system(size: icon * 0.2, weight: .bold).monospacedDigit())
                                Text("%").font(.system(size: icon * 0.12, weight: .semibold))
                            }
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: icon * 0.48)
                }
            }
            .padding(DockMetrics.inset(icon))
        }
        .modifier(MetricsUser())
        .help(name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(Int((value * 100).rounded())) Prozent")
    }
}

/// A line of the last minute or so for CPU or memory.
struct UkishimaDockChart: View {
    @Environment(\.dockWidgetLook) private var look
    let kind: String
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var metrics = UkishimaSystemMetrics.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let memory = kind == "ram.chart"
        let history = memory ? metrics.memoryHistory : metrics.cpuHistory
        let value = memory ? metrics.memory : metrics.cpu
        let tint = look.readable(look.customAccent ?? (memory ? MetricTint.ram : MetricTint.cpu))
        let name = memory ? "Arbeitsspeicher" : "CPU"
        DockTile(vertical: vertical, width: DockWidgetWidths.value(kind, width, icon: icon)) {
            if vertical {
                Text("\(Int((value * 100).rounded()))%").font(.system(size: icon * 0.24, weight: .bold).monospacedDigit())
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(memory ? "RAM" : "CPU").foregroundStyle(tint)
                        Spacer()
                        Text("\(Int((value * 100).rounded()))%").monospacedDigit()
                    }
                    .font(.system(size: max(11, icon * 0.19), weight: .semibold))
                    UkishimaSparkline(values: history, maximum: 1, tint: tint)
                    if DockDensity(icon) >= .roomy, let low = history.min(), let high = history.max() {
                        Text("min \(Int((low * 100).rounded()))%  ·  max \(Int((high * 100).rounded()))%")
                            .font(.system(size: max(10, icon * 0.13), weight: .medium).monospacedDigit())
                            .foregroundStyle(DockMetrics.secondary)
                    }
                }
                .padding(DockMetrics.inset(icon))
            }
        }
        .modifier(MetricsUser())
        .help(name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(Int((value * 100).rounded())) Prozent")
    }
}

/// Free space on the startup disk, with a bar of what is used.
struct UkishimaDockDisk: View {
    @Environment(\.dockWidgetLook) private var look
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var metrics = UkishimaSystemMetrics.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let used = metrics.diskTotal > 0 ? 1 - Double(metrics.diskFree) / Double(metrics.diskTotal) : 0
        let free = UkishimaSystemMetrics.bytes(metrics.diskFree)
        DockTile(vertical: vertical, width: DockWidgetWidths.value("disk", width, icon: icon)) {
            VStack(alignment: .leading, spacing: icon * 0.06) {
                HStack(spacing: 4) {
                    Image(systemName: "internaldrive").foregroundStyle(look.symbolColor(look.readable(look.customAccent ?? MetricTint.ram)))
                    if !vertical { Text("Frei").foregroundStyle(DockMetrics.secondary) }
                }
                .font(.system(size: max(10, icon * 0.17), weight: .semibold))
                Text(free).font(.system(size: max(12, icon * (vertical ? 0.17 : 0.24)), weight: .bold).monospacedDigit())
                    .minimumScaleFactor(0.7)
                if !vertical {
                    GeometryReader { proxy in
                        Capsule().fill(DockMetrics.ink.opacity(0.14))
                            .overlay(alignment: .leading) { Capsule().fill(look.readable(look.customAccent ?? MetricTint.ram)).frame(width: proxy.size.width * used) }
                    }
                    .frame(height: 4)
                    if DockDensity(icon) >= .roomy {
                        Text("von " + UkishimaSystemMetrics.bytes(metrics.diskTotal))
                            .font(.system(size: max(10, icon * 0.13), weight: .medium))
                            .foregroundStyle(DockMetrics.secondary)
                    }
                }
            }
            .lineLimit(1)
            .padding(DockMetrics.inset(icon))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(MetricsUser())
        .help("Speicherplatz: \(free) frei von \(UkishimaSystemMetrics.bytes(metrics.diskTotal))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speicherplatz, \(free) frei")
    }
}

/// Download and upload right now, with their recent course when there is room.
struct UkishimaDockNetwork: View {
    @Environment(\.dockWidgetLook) private var look
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var metrics = UkishimaSystemMetrics.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let down = UkishimaSystemMetrics.rate(metrics.download), up = UkishimaSystemMetrics.rate(metrics.upload)
        DockTile(vertical: vertical, width: DockWidgetWidths.value("network", width, icon: icon)) {
            let layout = DockWidgetWidths.stacks("network", width, icon: icon)
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: icon * 0.06))
                : AnyLayout(HStackLayout(spacing: icon * 0.12))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Label(down, systemImage: "arrow.down").foregroundStyle(DockMetrics.ink)
                    Label(up, systemImage: "arrow.up").foregroundStyle(DockMetrics.secondary)
                }
                .labelStyle(TightLabel())
                .font(.system(size: max(10, icon * 0.17), weight: .semibold).monospacedDigit())
                .lineLimit(1)
                if !vertical && (width == .wide || DockWidgetWidths.stacks("network", width, icon: icon)) {
                    let top = max(1, (metrics.downloadHistory + metrics.uploadHistory).max() ?? 1)
                    ZStack {
                        UkishimaSparkline(values: metrics.uploadHistory, maximum: top, tint: MetricTint.up)
                        UkishimaSparkline(values: metrics.downloadHistory, maximum: top, tint: look.readable(look.customAccent ?? MetricTint.down))
                    }
                }
            }
            .padding(DockMetrics.inset(icon))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(MetricsUser())
        .help("Netzwerk: \(down) herunter, \(up) hoch")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Netzwerk, \(down) herunter, \(up) hoch")
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// A small line chart filling its space, oldest value on the left.
private struct UkishimaSparkline: View {
    let values: [Double]
    let maximum: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let count = max(2, UkishimaSystemMetrics.historyLength)
            let step = size.width / CGFloat(count - 1)
            let offset = CGFloat(count - values.count) * step
            let points = values.enumerated().map { index, value in
                CGPoint(x: offset + CGFloat(index) * step,
                        y: size.height - CGFloat(min(1, value / max(maximum, 0.0001))) * size.height)
            }
            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: CGPoint(x: first.x, y: size.height))
                    points.forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: points.last?.x ?? first.x, y: size.height))
                    path.closeSubpath()
                }
                .fill(tint.opacity(0.18))
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
