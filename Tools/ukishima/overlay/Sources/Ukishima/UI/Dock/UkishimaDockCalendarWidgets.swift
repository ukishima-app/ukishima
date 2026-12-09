// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

// MARK: - Shared

/// Calendar helpers for the dock's calendar widgets: Monday first, events per day.
enum DockCalendar {
    static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    /// Every event that touches `day`, all-day ones first, then by start.
    @MainActor
    static func events(on day: Date, from events: [NotchCalendarEvent]) -> [NotchCalendarEvent] {
        guard NotchCalendarSupport.isEnabled() else { return [] }
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return events.filter { $0.start < end && $0.end > start }.sorted {
            if $0.allDay != $1.allDay { return $0.allDay }
            return $0.start < $1.start
        }
    }

    /// The days of the month that have at least one event.
    @MainActor
    static func busyDays(_ events: [NotchCalendarEvent]) -> Set<Date> {
        guard NotchCalendarSupport.isEnabled() else { return [] }
        return Set(events.map { calendar.startOfDay(for: $0.start) })
    }

    static func color(_ event: NotchCalendarEvent) -> Color {
        Color(red: event.color.red, green: event.color.green, blue: event.color.blue)
    }

    static let weekday: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EE"); return f }()
    static let month: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMM"); return f }()
    static let monthLong: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMMM"); return f }()
}

/// Weekday, day and month stacked: the face of a tear-off calendar.
private struct DockDateBlock: View {
    let date: Date
    let icon: CGFloat
    var showsMonth = true
    @Environment(\.dockWidgetLook) private var look

    var body: some View {
        VStack(spacing: 0) {
            Text(DockCalendar.weekday.string(from: date).replacingOccurrences(of: ".", with: ""))
                .font(.system(size: max(9, icon * 0.15), weight: .semibold))
                .foregroundStyle(look.accent)
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: icon * (showsMonth ? 0.36 : 0.42), weight: .semibold).monospacedDigit())
                .foregroundStyle(DockMetrics.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if showsMonth {
                Text(DockCalendar.month.string(from: date).replacingOccurrences(of: ".", with: ""))
                    .font(.system(size: max(9, icon * 0.14), weight: .medium))
                    .foregroundStyle(DockMetrics.secondary)
            }
        }
        .fixedSize()
    }
}

/// One event: its calendar's colour, its title and its time.
private struct DockEventRow: View {
    let event: NotchCalendarEvent
    let icon: CGFloat
    var showsTime = true
    @Environment(\.dockWidgetLook) private var look

    var body: some View {
        HStack(spacing: 6) {
            Capsule().fill(look.readable(DockCalendar.color(event))).frame(width: 2.5, height: icon * 0.18)
            Text(event.title.isEmpty ? "Ohne Titel" : event.title).fontWeight(.semibold)
            Spacer(minLength: 4)
            if showsTime {
                Text(event.allDay ? "Ganztägig" : DockFormat.time.string(from: event.start))
                    .foregroundStyle(DockMetrics.secondary)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
    }
}

/// How many event rows fit beside a block of this height.
private func eventRows(_ icon: CGFloat) -> Int { max(1, DockDensity(icon).rows) }
private func eventFont(_ icon: CGFloat) -> Font { .system(size: max(11, icon * 0.17)) }

// MARK: - Datum

/// Today's date as a calendar leaf.
struct UkishimaDockDate: View {
    let vertical: Bool
    @Environment(\.dockIcon) private var icon

    var body: some View {
        TimelineView(.everyMinute) { context in
            DockTile(vertical: vertical, width: DockWidgetWidths.value("date", .normal, icon: icon)) {
                DockDateBlock(date: context.date, icon: icon, showsMonth: DockDensity(icon) >= .regular)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(context.date.formatted(date: .complete, time: .omitted))
        }
    }
}

// MARK: - Monatskalender

/// The month as a grid, today marked; small docks show the weeks around today.
struct UkishimaDockMiniMonth: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var calendarService = NotchCalendarService.shared
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockEdge) private var edge

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            DockTile(vertical: vertical, width: DockWidgetWidths.value("minimonth", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("minimonth")) {
                HStack(spacing: icon * 0.2) {
                    if !vertical, width != .narrow {
                        DockDateBlock(date: now, icon: icon)
                    }
                    grid(now)
                }
                .padding(DockMetrics.inset(icon) * 0.7)
            }
            .contentShape(Rectangle())
            .onTapGesture { UkishimaDockPopup.shared.toggle("agenda", edge: edge) { UkishimaDockAgendaList() } }
            .help("Alle Termine anzeigen")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(DockCalendar.monthLong.string(from: now))
            .accessibilityAddTraits(.isButton)
        }
    }

    /// Weeks to show: the whole month once there is room, else the week before, this one and the next.
    private func weeks(_ now: Date) -> [[Date?]] {
        let calendar = DockCalendar.calendar
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let full = DockDensity(icon) >= .roomy || vertical
        var starts: [Date] = []
        if full, let month = calendar.dateInterval(of: .month, for: now) {
            var start = calendar.dateInterval(of: .weekOfYear, for: month.start)?.start ?? month.start
            while start < month.end {
                starts.append(start)
                start = calendar.date(byAdding: .day, value: 7, to: start) ?? month.end
            }
            return starts.map { week in
                (0..<7).map { offset in
                    let day = calendar.date(byAdding: .day, value: offset, to: week) ?? week
                    return calendar.isDate(day, equalTo: now, toGranularity: .month) ? day : nil
                }
            }
        }
        starts = [-7, 0, 7].compactMap { calendar.date(byAdding: .day, value: $0, to: thisWeek) }
        return starts.map { week in (0..<7).map { calendar.date(byAdding: .day, value: $0, to: week) } }
    }

    private func grid(_ now: Date) -> some View {
        let calendar = DockCalendar.calendar
        let rows = weeks(now)
        let busy = DockCalendar.busyDays(calendarService.events)
        // Header plus the weeks share the height; the font follows the row height.
        let inner = (vertical ? icon * DockWidgetWidths.verticalHeight("minimonth") : icon) - DockMetrics.inset(icon) * 1.4
        let row = inner / CGFloat(rows.count + 1)
        let size = max(7, min(row * 0.72, icon * 0.16))
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(0..<7, id: \.self) { index in
                    Text(["M", "D", "M", "D", "F", "S", "S"][index])
                        .foregroundStyle(DockMetrics.secondary)
                        .frame(maxWidth: .infinity, minHeight: row)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
                GridRow {
                    ForEach(0..<7, id: \.self) { index in
                        if let day = week[index] {
                            let today = calendar.isDate(day, inSameDayAs: now)
                            let other = !calendar.isDate(day, equalTo: now, toGranularity: .month)
                            Text(day.formatted(.dateTime.day()))
                                .underline(busy.contains(calendar.startOfDay(for: day)) && !today, color: DockMetrics.ink.opacity(0.5))
                                .foregroundStyle(today ? look.onAccent : other ? DockMetrics.ink.opacity(0.35) : DockMetrics.ink)
                                .padding(.horizontal, 2)
                                .background(Capsule().fill(today ? look.accent : .clear))
                                .frame(maxWidth: .infinity, minHeight: row)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: row)
                        }
                    }
                }
            }
        }
        .font(.system(size: size, weight: .semibold).monospacedDigit())
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}

// MARK: - Anstehend

/// Today's date beside the next events.
struct UkishimaDockUpcoming: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var calendarService = NotchCalendarService.shared
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockEdge) private var edge

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let events = NotchCalendarSupport.isEnabled()
                ? UkishimaDockAgendaList.groups(calendarService.events, now: now).flatMap(\.events) : []
            DockTile(vertical: vertical, width: DockWidgetWidths.value("upcoming", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("upcoming")) {
                if vertical {
                    VStack(spacing: 4) {
                        DockDateBlock(date: now, icon: icon)
                        if !events.isEmpty {
                            Text("\(events.count)")
                                .font(.system(size: max(9, icon * 0.15), weight: .semibold))
                                .foregroundStyle(look.onAccent)
                                .padding(.horizontal, 6)
                                .background(Capsule().fill(look.accent))
                        }
                    }
                } else {
                    HStack(spacing: icon * 0.2) {
                        DockDateBlock(date: now, icon: icon)
                            .frame(width: icon * 0.75)
                        VStack(alignment: .leading, spacing: 2) {
                            if DockDensity(icon) >= .roomy {
                                Text("Anstehend")
                                    .font(.system(size: max(10, icon * 0.14), weight: .semibold))
                                    .foregroundStyle(look.accent)
                            }
                            if events.isEmpty {
                                Text("Keine Termine").foregroundStyle(DockMetrics.secondary)
                            } else {
                                ForEach(events.prefix(eventRows(icon))) { event in
                                    DockEventRow(event: event, icon: icon, showsTime: width != .narrow)
                                }
                            }
                        }
                        .font(eventFont(icon))
                        .frame(maxWidth: .infinity, alignment: .leading)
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
}

// MARK: - Nur Termine

/// The next events and nothing else: no date, just colour, title and time.
struct UkishimaDockEventList: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var calendarService = NotchCalendarService.shared
    @Environment(\.dockIcon) private var icon
    @Environment(\.dockEdge) private var edge

    var body: some View {
        TimelineView(.everyMinute) { context in
            let events = NotchCalendarSupport.isEnabled()
                ? UkishimaDockAgendaList.groups(calendarService.events, now: context.date).flatMap(\.events) : []
            DockTile(vertical: vertical, width: DockWidgetWidths.value("events", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("events")) {
                VStack(alignment: .leading, spacing: 2) {
                    if events.isEmpty {
                        Text("Keine Termine").foregroundStyle(DockMetrics.secondary)
                    } else {
                        ForEach(events.prefix(vertical ? 2 : eventRows(icon))) { event in
                            DockEventRow(event: event, icon: icon, showsTime: !vertical && width != .narrow)
                        }
                    }
                }
                .font(eventFont(icon))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DockMetrics.inset(icon))
            }
            .contentShape(Rectangle())
            .onTapGesture { UkishimaDockPopup.shared.toggle("agenda", edge: edge) { UkishimaDockAgendaList() } }
            .help("Alle Termine anzeigen")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }
}

// MARK: - Tag zum Blättern

/// One day's events, with arrows to the days before and after.
struct UkishimaDockDayBrowser: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var calendarService = NotchCalendarService.shared
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockIcon) private var icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let day = DockCalendar.calendar.date(byAdding: .day, value: offset, to: now) ?? now
            let events = DockCalendar.events(on: day, from: calendarService.events)
            DockTile(vertical: vertical, width: DockWidgetWidths.value("daybrowser", width, icon: icon),
                     verticalHeight: DockWidgetWidths.verticalHeight("daybrowser")) {
                if vertical {
                    VStack(spacing: 2) {
                        DockDateBlock(date: day, icon: icon, showsMonth: false)
                        arrows
                    }
                } else {
                    HStack(spacing: icon * 0.2) {
                        VStack(spacing: icon * 0.04) {
                            DockDateBlock(date: day, icon: icon, showsMonth: false)
                            if DockDensity(icon) >= .regular { arrows }
                        }
                        .frame(width: icon * 0.8)
                        VStack(alignment: .leading, spacing: 2) {
                            if events.isEmpty {
                                Text(offset == 0 ? "Heute frei" : "Keine Termine").foregroundStyle(DockMetrics.secondary)
                            } else {
                                ForEach(events.prefix(eventRows(icon))) { event in
                                    DockEventRow(event: event, icon: icon, showsTime: width != .narrow)
                                }
                            }
                        }
                        .font(eventFont(icon))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(offset)
                        .transition(.opacity)
                    }
                    .padding(.horizontal, DockMetrics.inset(icon))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            .accessibilityAction(named: "Nächster Tag") { step(1) }
            .accessibilityAction(named: "Voriger Tag") { step(-1) }
        }
    }

    /// Back and forward a day; holding either arrow returns to today.
    private var arrows: some View {
        HStack(spacing: icon * 0.12) {
            arrow("chevron.left", label: "Voriger Tag") { step(-1) }
            arrow("chevron.right", label: "Nächster Tag") { step(1) }
        }
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: max(8, icon * 0.13), weight: .bold))
                .foregroundStyle(DockMetrics.secondary)
                .frame(width: max(16, icon * 0.28), height: max(16, icon * 0.28))
                .background(Circle().fill(DockMetrics.ink.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(DockPressStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in jump(to: 0) })
        .help(label + " (gedrückt halten: heute)")
        .accessibilityLabel(label)
    }

    private func step(_ by: Int) { jump(to: min(max(offset + by, -14), 28)) }

    private func jump(to target: Int) {
        if reduceMotion { offset = target } else {
            withAnimation(.easeOut(duration: 0.18)) { offset = target }
        }
    }
}

// MARK: - Monatsfortschritt

/// The month as dots, one per day, with the days left.
struct UkishimaDockMonthDots: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @Environment(\.dockWidgetLook) private var look
    @Environment(\.dockIcon) private var icon

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = DockCalendar.calendar
            let now = context.date
            let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
            let passed = calendar.component(.day, from: now) - 1
            DockTile(vertical: vertical, width: DockWidgetWidths.value("monthdots", width, icon: icon)) {
                VStack(alignment: .leading, spacing: icon * 0.08) {
                    Canvas { context, size in
                        let rows = vertical ? 6 : 2
                        let columns = Int(ceil(Double(days) / Double(rows)))
                        let step = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
                        let dot = step * 0.72
                        for index in 0..<days {
                            let row = index / columns, column = index % columns
                            let rect = CGRect(x: CGFloat(column) * step, y: CGFloat(row) * step, width: dot, height: dot)
                            let color: Color = index == passed ? look.accent : DockMetrics.ink.opacity(index < passed ? 0.85 : 0.22)
                            context.fill(Path(ellipseIn: rect), with: .color(color))
                        }
                    }
                    .frame(height: vertical ? icon * 0.6 : icon * 0.4)
                    if !vertical {
                        HStack {
                            Text(DockCalendar.month.string(from: now).replacingOccurrences(of: ".", with: ""))
                            Spacer()
                            Text("noch \(days - passed - 1) Tage")
                        }
                        .font(.system(size: max(10, icon * 0.16), weight: .medium, design: .monospaced))
                        .foregroundStyle(DockMetrics.secondary)
                        .lineLimit(1)
                    }
                }
                .padding(DockMetrics.inset(icon))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(DockCalendar.monthLong.string(from: now)), noch \(days - passed - 1) Tage")
        }
    }
}

// MARK: - Warning before events

private struct DockAlertFillKey: EnvironmentKey { static let defaultValue: Color? = nil }

extension EnvironmentValues {
    /// A colour that overrides a tile's own, for a warning.
    var dockAlertFill: Color? {
        get { self[DockAlertFillKey.self] }
        set { self[DockAlertFillKey.self] = newValue }
    }
}

/// Colours a calendar widget's tile around an event: yellow from five minutes
/// before, red from thirty seconds before until it ends. With blinking, the
/// red pulses for the first minutes, unless Reduce Motion is on.
struct DockEventAlert<Content: View>: View {
    let on: Bool
    let blink: Bool
    @ViewBuilder let content: Content
    @ObservedObject private var calendarService = NotchCalendarService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if on {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let level = DockEventLevel.of(calendarService.events, now: context.date)
                // Blinking only around the start; a running event stays steadily red.
                let dim = blink && !reduceMotion && level == .starting && Int(context.date.timeIntervalSince1970) % 2 == 1
                content
                    .environment(\.dockAlertFill, level == .soon ? DockEventLevel.yellow
                                 : level == .none ? nil : DockEventLevel.red.opacity(dim ? 0.55 : 1))
                    .animation(.easeInOut(duration: 0.45), value: dim)
                    .animation(.easeOut(duration: 0.3), value: level)
            }
        } else {
            content
        }
    }

}

/// How close the next event is.
enum DockEventLevel {
    /// Soon: within five minutes. Starting: from 30 seconds before to five minutes after. Running: after that, until it ends.
    case none, soon, starting, running

    static let yellow = Color(red: 0.98, green: 0.78, blue: 0.20)
    static let red = Color(red: 0.80, green: 0.16, blue: 0.12)

    @MainActor
    static func of(_ events: [NotchCalendarEvent], now: Date) -> DockEventLevel {
        guard NotchCalendarSupport.isEnabled() else { return .none }
        var result = DockEventLevel.none
        for event in events where !event.allDay && event.end > now {
            let ahead = event.start.timeIntervalSince(now)
            if ahead <= 30 { return ahead > -300 ? .starting : .running }
            if ahead <= 300 { result = .soon }
        }
        return result
    }
}
