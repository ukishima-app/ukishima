// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Shared look of the overview cards: a flat tint on the island, no glass,
/// so the island alone carries the material.
enum UkishimaCardStyle {
    static let radius: CGFloat = 18
    static let padding: CGFloat = 14
    static let fill = Color.white.opacity(0.08)
    /// Shu red, kept for "now": today, a running timer, the play button.
    static let accent = Color(red: 0.75294, green: 0.22353, blue: 0.16863)
    static let secondary = Color.white.opacity(0.7)
}

/// Every round button on the overview: one shape, a short press.
struct UkishimaRoundButtonStyle: ButtonStyle {
    var diameter: CGFloat = 30
    var prominent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: diameter * 0.4, weight: .semibold))
            .foregroundStyle(prominent ? Color.black : Color.white)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(prominent ? Color.white : Color.white.opacity(0.14)))
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

// MARK: - Music

struct UkishimaMusicCard: View {
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        if let playback = music.playback {
            playing(playback)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(UkishimaCardStyle.secondary)
                Text("Gerade läuft nichts")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(UkishimaCardStyle.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UkishimaCardStyle.fill)
            .accessibilityElement(children: .combine)
        }
    }

    private func playing(_ playback: NotchPlayback) -> some View {
        ZStack(alignment: .bottomLeading) {
            cover
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(playback.track.title ?? "Unbekannter Titel")
                        .font(.system(size: 14, weight: .semibold))
                    if let artist = playback.track.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .lineLimit(1)
                progress(playback)
                HStack(spacing: 10) {
                    Button { music.send(.previous) } label: { Image(systemName: "backward.fill") }
                        .buttonStyle(UkishimaRoundButtonStyle())
                        .disabled(!music.canPerform(.previous))
                        .help("Zurück")
                    Button { music.send(.toggle) } label: {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(UkishimaRoundButtonStyle(diameter: 34, prominent: true))
                    .help(playback.isPlaying ? "Pause" : "Abspielen")
                    Button { music.send(.next) } label: { Image(systemName: "forward.fill") }
                        .buttonStyle(UkishimaRoundButtonStyle())
                        .disabled(!music.canPerform(.next))
                        .help("Weiter")
                }
                .frame(maxWidth: .infinity)
            }
            .padding(UkishimaCardStyle.padding)
        }
    }

    @ViewBuilder private var cover: some View {
        if let artwork = music.artwork {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .accessibilityHidden(true)
        } else {
            UkishimaCardStyle.accent.opacity(0.6)
        }
    }

    private func progress(_ playback: NotchPlayback) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let running = playback.isPlaying ? context.date.timeIntervalSince(playback.sampledAt) * playback.rate : 0
            let elapsed = min(playback.duration, max(0, playback.elapsed + running))
            let fraction = playback.duration > 0 ? elapsed / playback.duration : 0
            VStack(spacing: 3) {
                GeometryReader { proxy in
                    Capsule().fill(.white.opacity(0.3))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: proxy.size.width * fraction)
                        }
                }
                .frame(height: 4)
                HStack {
                    Text(Self.time(elapsed))
                    Spacer()
                    Text(Self.time(playback.duration))
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
            }
            .opacity(playback.hasPosition && playback.duration > 0 ? 1 : 0)
            .accessibilityHidden(true)
        }
    }

    private static func time(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Month

struct UkishimaMonthCard: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let today = calendar.component(.day, from: context.date)
            let days = calendar.range(of: .day, in: .month, for: context.date)?.count ?? 30
            VStack(alignment: .leading, spacing: 0) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                    ForEach(1...days, id: \.self) { day in
                        Circle()
                            .fill(day == today ? UkishimaCardStyle.accent
                                  : day < today ? Color.white : Color.white.opacity(0.2))
                            .frame(width: 9, height: 9)
                    }
                }
                Spacer(minLength: 8)
                HStack {
                    Text(context.date.formatted(.dateTime.month(.wide)))
                    Spacer()
                    Text(days - today == 1 ? "1 Tag übrig" : "\(days - today) Tage übrig")
                        .foregroundStyle(UkishimaCardStyle.secondary)
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            }
            .padding(UkishimaCardStyle.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(UkishimaCardStyle.fill)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(context.date.formatted(.dateTime.month(.wide))), noch \(days - today) Tage")
        }
    }
}

// MARK: - Agenda

struct UkishimaAgendaCard: View {
    @ObservedObject private var calendarService = NotchCalendarService.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 10) {
                Text(context.date.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                week(context.date)
                events(context.date)
                Spacer(minLength: 0)
            }
            .padding(UkishimaCardStyle.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(UkishimaCardStyle.fill)
        }
    }

    private func week(_ now: Date) -> some View {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDate(day, inSameDayAs: now)
                VStack(spacing: 3) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)).prefix(2))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(UkishimaCardStyle.secondary)
                    Text("\(calendar.component(.day, from: day))")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(isToday ? UkishimaCardStyle.accent : .clear))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func events(_ now: Date) -> some View {
        if !NotchCalendarSupport.isEnabled() {
            Text("Kalender in den Notch-Einstellungen einschalten")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(UkishimaCardStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let upcoming = calendarService.events.filter { $0.end > now }.prefix(2)
            if upcoming.isEmpty {
                Text("Keine Termine mehr")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(UkishimaCardStyle.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(upcoming)) { event in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(UkishimaCardStyle.secondary).frame(width: 6, height: 6)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title.isEmpty ? "Ohne Titel" : event.title)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(Self.when(event, now: now))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(UkishimaCardStyle.secondary)
                            }
                            .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private static func when(_ event: NotchCalendarEvent, now: Date) -> String {
        let day = Calendar.current.isDate(event.start, inSameDayAs: now)
            ? "" : event.start.formatted(.dateTime.weekday(.abbreviated).day()) + ", "
        if event.allDay { return day + "ganztägig" }
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        return day + event.start.formatted(time) + " bis " + event.end.formatted(time)
    }
}

// MARK: - Weather

/// The place, the temperature large, the sky and the day's range below.
struct UkishimaWeatherCard: View {
    @ObservedObject private var weather = UkishimaWeather.shared

    var body: some View {
        let report = weather.report
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(report?.place ?? weather.place)
                    .font(.system(size: 12))
                    .foregroundStyle(UkishimaCardStyle.secondary)
                    .lineLimit(1)
                Text(report.map { UkishimaWeatherCode.degrees($0.temperature) } ?? "…")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 6)
            if let report {
                VStack(alignment: .leading, spacing: 2) {
                    Text(UkishimaWeatherCode.text(report.code))
                        .font(.system(size: 12))
                        .lineLimit(1)
                    Text("H \(UkishimaWeatherCode.degrees(report.high)) · T \(UkishimaWeatherCode.degrees(report.low))")
                        .font(.system(size: 12))
                        .foregroundStyle(UkishimaCardStyle.secondary)
                        .lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(UkishimaCardStyle.fill)
        .accessibilityElement(children: .combine)
        .onAppear { weather.start() }
    }
}
