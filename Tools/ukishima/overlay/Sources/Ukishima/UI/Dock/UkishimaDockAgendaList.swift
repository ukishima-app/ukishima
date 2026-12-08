// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Every event of the coming days, grouped by day, from the calendars the
/// notch reads. A click opens the event in Calendar.
struct UkishimaDockAgendaList: View {
    @ObservedObject private var calendar = NotchCalendarService.shared

    private static let days = 7

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let groups = Self.groups(calendar.events, now: now)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Termine").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button("Kalender öffnen") { Self.open(nil) }
                        .buttonStyle(UkishimaDockAgendaPillStyle())
                }
                if !NotchCalendarSupport.isEnabled() {
                    note("Der Kalender ist in den Notch-Einstellungen ausgeschaltet.")
                } else if groups.isEmpty {
                    note("Keine Termine in den nächsten \(Self.days) Tagen.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(groups, id: \.day) { group in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(Self.dayTitle(group.day, now: now))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.7))
                                    ForEach(group.events) { event in row(event, now: now) }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 420)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 360)
            .foregroundStyle(.white)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.7))
    }

    private func row(_ event: NotchCalendarEvent, now: Date) -> some View {
        let running = !event.allDay && event.start <= now && event.end > now
        return HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(Color(red: event.color.red, green: event.color.green, blue: event.color.blue))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title.isEmpty ? "Ohne Titel" : event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(Self.timeText(event, running: running) + " · " + event.calendar)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let url = event.meetingURL {
                Button("Beitreten") { NSWorkspace.shared.open(url); UkishimaDockPopup.shared.close() }
                    .buttonStyle(UkishimaDockAgendaPillStyle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(running ? 0.14 : 0.06)))
        .contentShape(Rectangle())
        .onTapGesture { Self.open(event) }
        .help("In Kalender öffnen")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { Self.open(event) }
    }

    // MARK: - Text

    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    private static func timeText(_ event: NotchCalendarEvent, running: Bool) -> String {
        if event.allDay { return "Ganztägig" }
        let range = time.string(from: event.start) + "–" + time.string(from: event.end)
        return running ? range + " · läuft" : range
    }

    private static func dayTitle(_ day: Date, now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: now) { return "Heute" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return "Morgen"
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    // MARK: - Data

    struct DayGroup {
        let day: Date
        let events: [NotchCalendarEvent]
    }

    /// Events that have not ended, for today and the next days; all-day
    /// events first within their day, then by start.
    static func groups(_ events: [NotchCalendarEvent], now: Date) -> [DayGroup] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let last = calendar.date(byAdding: .day, value: days, to: today) else { return [] }
        let open = events.filter { $0.end > now && $0.start < last }
        var byDay: [Date: [NotchCalendarEvent]] = [:]
        for event in open {
            let day = max(calendar.startOfDay(for: event.start), today)
            byDay[day, default: []].append(event)
        }
        return byDay.keys.sorted().map { day in
            DayGroup(day: day, events: byDay[day, default: []].sorted {
                if $0.allDay != $1.allDay { return $0.allDay }
                return $0.start < $1.start
            })
        }
    }

    static func open(_ event: NotchCalendarEvent?) {
        UkishimaDockPopup.shared.close()
        guard let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if let url = event.flatMap({ NotchCalendarSupport.eventURL($0) }) {
            NSWorkspace.shared.open([url], withApplicationAt: application, configuration: configuration)
        } else {
            NSWorkspace.shared.openApplication(at: application, configuration: configuration)
        }
    }
}

/// The round pill buttons in the list.
private struct UkishimaDockAgendaPillStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.22 : 0.14)))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
