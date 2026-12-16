// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Foundation
import AppKit
import CoreLocation
import SwiftUI

/// The weather for the dock's weather widgets: for places in Germany from the
/// Deutscher Wetterdienst through Bright Sky, elsewhere from Open-Meteo; if one
/// fails, the other steps in. No account, no key. One place for all widgets,
/// loaded every 15 minutes while a weather widget is in use.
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

    /// A place found for the name typed: where it is, its name and its country.
    struct Spot {
        let latitude: Double
        let longitude: Double
        let name: String
        let country: String?
    }

    private var coordinates: Spot?
    /// Who the weather shown comes from, for the widgets' tooltip.
    @Published private(set) var source = "Open-Meteo"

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
        // After sleep the network takes a moment; load again once the Mac is awake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    UkishimaWeather.shared.failures = 0
                    UkishimaWeather.shared.retry(after: 5)
                }
            }
        Task { await load() }
    }

    /// Failed loads in a row, for the wait before the next try.
    private var failures = 0
    private var retryTask: Task<Void, Never>?

    /// A failed load tries again soon: after 10 seconds, then 30, 60, up to 5 minutes.
    private func retry(after seconds: Double) {
        retryTask?.cancel()
        retryTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await UkishimaWeather.shared.load()
        }
    }

    func load() async {
        guard state != .loading else { return }
        state = .loading
        do {
            let spot = try await resolve()
            report = try await report(for: spot)
            state = .idle
            failures = 0
        } catch {
            state = .failed(error.localizedDescription)
            failures += 1
            retry(after: min(300, [10.0, 30, 60, 120][min(failures - 1, 3)] * (failures > 4 ? 2.5 : 1)))
        }
    }

    // MARK: Place

    private struct LookupError: LocalizedError {
        let errorDescription: String?
    }

    /// The DWD first for places in Germany, Open-Meteo first elsewhere; the other if the first fails.
    private func report(for spot: Spot) async throws -> Report {
        let german = spot.country?.uppercased() == "DE"
        let dwd = "Deutscher Wetterdienst (Bright Sky)"
        do {
            let report = german ? try await brightSky(spot) : try await forecast(spot)
            source = german ? dwd : "Open-Meteo"
            return report
        } catch {
            let report = german ? try await forecast(spot) : try await brightSky(spot)
            source = german ? "Open-Meteo" : dwd
            return report
        }
    }

    private func resolve() async throws -> Spot {
        if let coordinates { return coordinates }
        let spot: Spot
        if let found = try? await appleLookup() {
            spot = found
        } else {
            spot = try await openMeteoLookup()
        }
        coordinates = spot
        return spot
    }

    /// The place from Apple's own lookup, the same as in Maps.
    private func appleLookup() async throws -> Spot? {
        let marks = try await CLGeocoder().geocodeAddressString(place)
        guard let mark = marks.first, let location = mark.location else { return nil }
        return Spot(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                    name: mark.locality ?? mark.name ?? place, country: mark.isoCountryCode)
    }

    private func openMeteoLookup() async throws -> Spot {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [URLQueryItem(name: "name", value: place), URLQueryItem(name: "count", value: "1"),
                                 URLQueryItem(name: "language", value: "de"), URLQueryItem(name: "format", value: "json")]
        struct Answer: Decodable {
            struct Place: Decodable {
                let name: String; let latitude: Double; let longitude: Double; let country_code: String?
            }
            let results: [Place]?
        }
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        guard let found = try JSONDecoder().decode(Answer.self, from: data).results?.first else {
            throw LookupError(errorDescription: "„\(place)“ nicht gefunden")
        }
        return Spot(latitude: found.latitude, longitude: found.longitude, name: found.name, country: found.country_code)
    }

    // MARK: Bright Sky (Deutscher Wetterdienst)

    private func brightSky(_ spot: Spot) async throws -> Report {
        let zone = TimeZone.current.identifier
        func url(_ path: String, _ extra: [URLQueryItem]) -> URL {
            var components = URLComponents(string: "https://api.brightsky.dev/\(path)")!
            components.queryItems = [URLQueryItem(name: "lat", value: String(spot.latitude)),
                                     URLQueryItem(name: "lon", value: String(spot.longitude)),
                                     URLQueryItem(name: "tz", value: zone)] + extra
            return components.url!
        }
        struct Record: Decodable {
            let timestamp: String
            let temperature: Double?
            let relative_humidity: Double?
            let wind_speed_10: Double?
            let wind_speed: Double?
            let icon: String?
            let precipitation_probability: Double?
        }
        struct Now: Decodable { let weather: Record }
        struct Hours: Decodable { let weather: [Record] }

        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let now = Date()
        let today = day.string(from: now)
        let last = day.string(from: now.addingTimeInterval(2 * 86_400))

        async let nowData = Self.fetch(url("current_weather", []))
        async let hoursData = Self.fetch(url("weather", [URLQueryItem(name: "date", value: today),
                                                         URLQueryItem(name: "last_date", value: last)]))
        let current = try JSONDecoder().decode(Now.self, from: try await nowData).weather
        let records = try JSONDecoder().decode(Hours.self, from: try await hoursData).weather

        let stamp = ISO8601DateFormatter()
        let dated = records.compactMap { record -> (Date, Record)? in
            stamp.date(from: record.timestamp).map { ($0, record) }
        }
        let calendar = Calendar.current
        let todays = dated.filter { calendar.isDate($0.0, inSameDayAs: now) }
        let temperatures = todays.compactMap { $0.1.temperature }
        guard let temperature = current.temperature ?? dated.first(where: { $0.0 >= now })?.1.temperature else {
            throw LookupError(errorDescription: "Keine Werte vom DWD für diesen Ort")
        }
        let sun = Self.sun(on: now, latitude: spot.latitude, longitude: spot.longitude)
        func isDay(_ date: Date, _ icon: String?) -> Bool {
            if let icon, icon.hasSuffix("-night") { return false }
            if let icon, icon.hasSuffix("-day") { return true }
            let times = Self.sun(on: date, latitude: spot.latitude, longitude: spot.longitude)
            guard let rise = times.rise, let fall = times.set else { return true }
            return date > rise && date < fall
        }
        let hours = dated.compactMap { date, record -> Hour? in
            guard date > now, let value = record.temperature else { return nil }
            return Hour(time: date, temperature: value, code: Self.code(record.icon), isDay: isDay(date, record.icon))
        }
        return Report(
            place: spot.name,
            temperature: temperature,
            feelsLike: temperature,
            humidity: current.relative_humidity ?? todays.compactMap { $0.1.relative_humidity }.first ?? 0,
            wind: current.wind_speed_10 ?? todays.compactMap { $0.1.wind_speed }.first ?? 0,
            code: Self.code(current.icon ?? dated.first(where: { $0.0 >= now })?.1.icon),
            isDay: isDay(now, current.icon),
            high: temperatures.max() ?? temperature,
            low: temperatures.min() ?? temperature,
            sunrise: sun.rise,
            sunset: sun.set,
            rainChance: todays.compactMap { $0.1.precipitation_probability }.max(),
            hours: Array(hours.prefix(12)),
            loaded: now)
    }

    private static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LookupError(errorDescription: "Wetterdienst antwortet mit \(http.statusCode)")
        }
        return data
    }

    /// Bright Sky's icon as the WMO code the widgets draw from.
    private static func code(_ icon: String?) -> Int {
        switch icon {
        case "clear-day", "clear-night": return 0
        case "partly-cloudy-day", "partly-cloudy-night": return 2
        case "fog": return 45
        case "rain": return 61
        case "sleet": return 66
        case "snow": return 71
        case "hail": return 96
        case "thunderstorm": return 95
        default: return 3
        }
    }

    /// Sunrise and sunset for a day and place, worked out from the sun's path (NOAA's formulas).
    static func sun(on date: Date, latitude: Double, longitude: Double) -> (rise: Date?, set: Date?) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let local = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let noon = utc.date(from: DateComponents(year: local.year, month: local.month, day: local.day, hour: 12))
        else { return (nil, nil) }
        let dayOfYear = Double(utc.ordinality(of: .day, in: .year, for: noon) ?? 1)
        let g = 2 * Double.pi / 365 * (dayOfYear - 1)
        let equation = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g) - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
        let declination = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) - 0.006758 * cos(2 * g)
            + 0.000907 * sin(2 * g) - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
        let phi = latitude * .pi / 180
        let cosAngle = cos(90.833 * .pi / 180) / (cos(phi) * cos(declination)) - tan(phi) * tan(declination)
        guard cosAngle >= -1, cosAngle <= 1 else { return (nil, nil) }
        let angle = acos(cosAngle) * 180 / .pi
        let midnight = noon.addingTimeInterval(-12 * 3600)
        let rise = 720 - 4 * (longitude + angle) - equation
        let set = 720 - 4 * (longitude - angle) - equation
        return (midnight.addingTimeInterval(rise * 60), midnight.addingTimeInterval(set * 60))
    }

    // MARK: Open-Meteo

    private func forecast(_ spot: Spot) async throws -> Report {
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
                let temperature_2m: [Double?]
                let weather_code: [Int?]
                let is_day: [Int?]
            }
            struct Daily: Decodable {
                let temperature_2m_max: [Double?]
                let temperature_2m_min: [Double?]
                let sunrise: [Double?]
                let sunset: [Double?]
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
            guard time > now, index < hourly.temperature_2m.count, index < hourly.weather_code.count,
                  let temperature = hourly.temperature_2m[index], let code = hourly.weather_code[index] else { return nil }
            return Hour(time: time, temperature: temperature, code: code,
                        isDay: index < hourly.is_day.count ? (hourly.is_day[index] ?? 1) == 1 : true)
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
            high: (daily.temperature_2m_max.first ?? nil) ?? answer.current.temperature_2m,
            low: (daily.temperature_2m_min.first ?? nil) ?? answer.current.temperature_2m,
            sunrise: (daily.sunrise.first ?? nil).map { Date(timeIntervalSince1970: $0) },
            sunset: (daily.sunset.first ?? nil).map { Date(timeIntervalSince1970: $0) },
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
