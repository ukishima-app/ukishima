// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Foundation
import AppKit
import SwiftUI

/// The weather for the dock's weather widgets, from Open-Meteo: no account,
/// no key. One place for all of them, loaded every 15 minutes while a weather
/// widget is in use.
@MainActor
final class UkishimaWeather: ObservableObject {
    static let shared = UkishimaWeather()

    struct Hour: Identifiable {
        let time: Date
        let temperature: Double
        let code: Int
        let isDay: Bool
        var id: Date { time }
    }

    struct Report {
        let place: String
        let temperature: Double
        let feelsLike: Double
        let humidity: Double
        let wind: Double
        let code: Int
        let isDay: Bool
        let high: Double
        let low: Double
        let sunrise: Date?
        let sunset: Date?
        let rainChance: Double?
        let hours: [Hour]
        let loaded: Date
    }

    enum State: Equatable {
        case idle, loading, failed(String)
    }

    @Published private(set) var report: Report?
    @Published private(set) var state: State = .idle
    /// The place the person chose, as typed. Starts from the web weather widget's place, if there is one.
    @Published var place: String {
        didSet {
            guard place != oldValue else { return }
            UkishimaDockSettings.defaults.set(place, forKey: "weatherPlace")
            coordinates = nil
            Task { await load() }
        }
    }

    private var coordinates: (latitude: Double, longitude: Double, name: String)?

    /// The detailed forecast for this place in the browser: the week, hour by hour, from meteoblue.
    func openForecast() {
        var url: URL?
        if let spot = coordinates {
            let lat = String(format: "%.3f%@", abs(spot.latitude), spot.latitude >= 0 ? "N" : "S")
            let lon = String(format: "%.3f%@", abs(spot.longitude), spot.longitude >= 0 ? "E" : "W")
            url = URL(string: "https://www.meteoblue.com/de/wetter/woche/\(lat)\(lon)")
        } else if !place.isEmpty {
            var parts = URLComponents(string: "https://www.google.com/search")
            parts?.queryItems = [URLQueryItem(name: "q", value: "Wetter \(place)")]
            url = parts?.url
        }
        if let url { NSWorkspace.shared.open(url) }
    }
    private var timer: Timer?

    private init() {
        place = UkishimaDockSettings.defaults.string(forKey: "weatherPlace")
            ?? UkishimaWidgetStore.defaults.string(forKey: "settings.de.jblab.widgets.wetter.ort")
            ?? "Berlin"
    }

    /// Called by every weather widget as it appears; loads once and then every 15 minutes.
    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 15 * 60, repeats: true) { _ in
            MainActor.assumeIsolated { Task { await UkishimaWeather.shared.load() } }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task { await load() }
    }

    func load() async {
        guard state != .loading else { return }
        state = .loading
        do {
            let spot = try await resolve()
            report = try await forecast(spot)
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: Open-Meteo

    private struct LookupError: LocalizedError {
        let errorDescription: String?
    }

    private func resolve() async throws -> (latitude: Double, longitude: Double, name: String) {
        if let coordinates { return coordinates }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [URLQueryItem(name: "name", value: place), URLQueryItem(name: "count", value: "1"),
                                 URLQueryItem(name: "language", value: "de"), URLQueryItem(name: "format", value: "json")]
        struct Answer: Decodable {
            struct Place: Decodable { let name: String; let latitude: Double; let longitude: Double }
            let results: [Place]?
        }
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        guard let found = try JSONDecoder().decode(Answer.self, from: data).results?.first else {
            throw LookupError(errorDescription: "„\(place)“ nicht gefunden")
        }
        let spot = (latitude: found.latitude, longitude: found.longitude, name: found.name)
        coordinates = spot
        return spot
    }

    private func forecast(_ spot: (latitude: Double, longitude: Double, name: String)) async throws -> Report {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(spot.latitude)),
            URLQueryItem(name: "longitude", value: String(spot.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "2"),
        ]
        struct Answer: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let apparent_temperature: Double
                let relative_humidity_2m: Double
                let wind_speed_10m: Double
                let weather_code: Int
                let is_day: Int
            }
            struct Hourly: Decodable {
                let time: [Double]
                let temperature_2m: [Double]
                let weather_code: [Int]
                let is_day: [Int]
            }
            struct Daily: Decodable {
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
                let sunrise: [Double]
                let sunset: [Double]
                let precipitation_probability_max: [Double?]
            }
            let current: Current
            let hourly: Hourly
            let daily: Daily
        }
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let now = Date()
        let hourly = answer.hourly
        let hours = hourly.time.indices.compactMap { index -> Hour? in
            let time = Date(timeIntervalSince1970: hourly.time[index])
            guard time > now, index < hourly.temperature_2m.count, index < hourly.weather_code.count else { return nil }
            return Hour(time: time, temperature: hourly.temperature_2m[index], code: hourly.weather_code[index],
                        isDay: index < hourly.is_day.count ? hourly.is_day[index] == 1 : true)
        }
        let daily = answer.daily
        return Report(
            place: spot.name,
            temperature: answer.current.temperature_2m,
            feelsLike: answer.current.apparent_temperature,
            humidity: answer.current.relative_humidity_2m,
            wind: answer.current.wind_speed_10m,
            code: answer.current.weather_code,
            isDay: answer.current.is_day == 1,
            high: daily.temperature_2m_max.first ?? answer.current.temperature_2m,
            low: daily.temperature_2m_min.first ?? answer.current.temperature_2m,
            sunrise: daily.sunrise.first.map { Date(timeIntervalSince1970: $0) },
            sunset: daily.sunset.first.map { Date(timeIntervalSince1970: $0) },
            rainChance: daily.precipitation_probability_max.first ?? nil,
            hours: Array(hours.prefix(12)),
            loaded: now)
    }
}

/// What a WMO weather code means: a symbol, a word and a colour for the tile.
enum UkishimaWeatherCode {
    static func symbol(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func text(_ code: Int) -> String {
        switch code {
        case 0: return "Klar"
        case 1: return "Überwiegend klar"
        case 2: return "Teils bewölkt"
        case 3: return "Bedeckt"
        case 45, 48: return "Nebel"
        case 51...57: return "Nieselregen"
        case 61...67: return "Regen"
        case 71...77: return "Schnee"
        case 80...82: return "Schauer"
        case 85, 86: return "Schneeschauer"
        case 95...99: return "Gewitter"
        default: return "Bewölkt"
        }
    }

    /// Deep colours, so white text keeps at least 4.5:1 on every one.
    static func tint(_ code: Int, day: Bool) -> Color {
        guard day else { return Color(red: 0.09, green: 0.12, blue: 0.27) }
        switch code {
        case 0, 1: return Color(red: 0.15, green: 0.37, blue: 0.70)
        case 2: return Color(red: 0.20, green: 0.34, blue: 0.55)
        case 45, 48, 3: return Color(red: 0.27, green: 0.30, blue: 0.36)
        case 71...77, 85, 86: return Color(red: 0.30, green: 0.36, blue: 0.46)
        case 95...99: return Color(red: 0.24, green: 0.16, blue: 0.36)
        default: return Color(red: 0.14, green: 0.23, blue: 0.37)
        }
    }

    static func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
}
