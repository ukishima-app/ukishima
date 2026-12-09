// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// How one widget looks, chosen in Ichiba. Every field is optional: nil keeps
/// the widget's own default.
struct UkishimaWidgetStyle: Codable, Equatable {
    var background: String?
    var accent: String?
    /// Clock: seconds after the minutes.
    var seconds: Bool?
    /// Analog clock: a light face; off gives a face in the background colour.
    var lightFace: Bool?
    /// Digital clock: "standard", "minimal", "matrix" or "segment".
    var clockFace: String?
    /// Analog clock: "minimal", "modern" or "classic".
    var dialStyle: String?
    /// Music: the cover's colour as background.
    var coverTint: Bool?
    /// Weather: the tile takes the colour of the sky.
    var weatherTint: Bool?
    /// Symbols: "color" in their own colours, "accent" in the accent, "mono" in the text colour.
    var iconStyle: String?
    /// Calendar: yellow before an event, red as it starts.
    var eventAlert: Bool?
    /// Calendar: the red tile pulses while an event starts.
    var eventBlink: Bool?
}

/// The colours a widget can take: dark, bold and light tiles, or any colour
/// picked freely. Text turns dark on light tiles, so every one stays readable.
enum UkishimaWidgetPalette {
    struct Swatch: Identifiable {
        let id: String
        let title: String
        let color: Color
    }

    static let dark: [Swatch] = [
        Swatch(id: "standard", title: "Standard", color: Color(white: 0.08)),
        Swatch(id: "graphit", title: "Graphit", color: Color(red: 0.17, green: 0.17, blue: 0.19)),
        Swatch(id: "mitternacht", title: "Mitternacht", color: Color(red: 0.09, green: 0.13, blue: 0.26)),
        Swatch(id: "petrol", title: "Petrol", color: Color(red: 0.04, green: 0.22, blue: 0.24)),
        Swatch(id: "wald", title: "Wald", color: Color(red: 0.07, green: 0.21, blue: 0.14)),
        Swatch(id: "pflaume", title: "Pflaume", color: Color(red: 0.24, green: 0.11, blue: 0.25)),
        Swatch(id: "rost", title: "Rost", color: Color(red: 0.34, green: 0.12, blue: 0.07)),
    ]

    static let bold: [Swatch] = [
        Swatch(id: "zinnober", title: "Zinnober", color: Color(red: 0.80, green: 0.22, blue: 0.16)),
        Swatch(id: "kobalt", title: "Kobalt", color: Color(red: 0.13, green: 0.36, blue: 0.85)),
        Swatch(id: "smaragd", title: "Smaragd", color: Color(red: 0.05, green: 0.50, blue: 0.33)),
        Swatch(id: "violett", title: "Violett", color: Color(red: 0.45, green: 0.25, blue: 0.80)),
        Swatch(id: "magenta", title: "Magenta", color: Color(red: 0.75, green: 0.15, blue: 0.50)),
        Swatch(id: "sonne", title: "Sonne", color: Color(red: 0.99, green: 0.80, blue: 0.22)),
        Swatch(id: "mandarine", title: "Mandarine", color: Color(red: 1.00, green: 0.58, blue: 0.22)),
    ]

    static let light: [Swatch] = [
        Swatch(id: "papier", title: "Papier", color: Color(red: 0.96, green: 0.95, blue: 0.92)),
        Swatch(id: "minze", title: "Minze", color: Color(red: 0.62, green: 0.90, blue: 0.76)),
        Swatch(id: "himmel", title: "Himmel", color: Color(red: 0.62, green: 0.80, blue: 0.99)),
        Swatch(id: "flieder", title: "Flieder", color: Color(red: 0.80, green: 0.74, blue: 0.99)),
        Swatch(id: "rose", title: "Rosé", color: Color(red: 0.99, green: 0.74, blue: 0.78)),
        Swatch(id: "sand", title: "Sand", color: Color(red: 0.93, green: 0.85, blue: 0.68)),
    ]

    static var backgrounds: [Swatch] { dark + bold + light }

    static let accents: [Swatch] = [
        Swatch(id: "rot", title: "Rot", color: Color(red: 0.91, green: 0.341, blue: 0.29)),
        Swatch(id: "orange", title: "Orange", color: Color(red: 1, green: 0.62, blue: 0.26)),
        Swatch(id: "gelb", title: "Gelb", color: Color(red: 1, green: 0.83, blue: 0.27)),
        Swatch(id: "gruen", title: "Grün", color: Color(red: 0.36, green: 0.86, blue: 0.5)),
        Swatch(id: "blau", title: "Blau", color: Color(red: 0.35, green: 0.72, blue: 1)),
        Swatch(id: "violett", title: "Violett", color: Color(red: 0.72, green: 0.58, blue: 1)),
        Swatch(id: "weiss", title: "Weiß", color: .white),
        Swatch(id: "schwarz", title: "Schwarz", color: Color(white: 0.1)),
    ]

    /// A swatch by its id, or a free colour stored as "#RRGGBB".
    static func background(_ id: String?) -> Color? { Color(ukishimaHex: id) ?? backgrounds.first { $0.id == id }?.color }
    static func accent(_ id: String?) -> Color? { Color(ukishimaHex: id) ?? accents.first { $0.id == id }?.color }
}

extension Color {
    /// "#RRGGBB" to a colour; nil for anything else.
    init?(ukishimaHex text: String?) {
        guard let text, text.hasPrefix("#"), text.count == 7, let value = Int(text.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    /// The colour as "#RRGGBB", for storing a free choice.
    var ukishimaHex: String {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return "#000000" }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(color.redComponent), byte(color.greenComponent), byte(color.blueComponent))
    }

    /// Relative luminance after WCAG. Above 0.18 dark text reads better than white.
    var ukishimaLuminance: Double {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return 0 }
        func linear(_ value: CGFloat) -> Double {
            let v = Double(value)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
    }
}

/// What a widget in the dock draws with: its background, its accent and its options.
struct DockWidgetLook {
    var style = UkishimaWidgetStyle()
    /// Set by the tile: whether it is light, so text and the default accent turn dark.
    var lightTile = false
    /// Set by the tile: its luminance, to keep every colour on it readable.
    var tileLuminance = 0.0

    var background: Color { UkishimaWidgetPalette.background(style.background) ?? DockMetrics.tile }
    /// The chosen accent, or the red of the app icon; a deeper red on light
    /// tiles. On a tile it would vanish on, such as red on red, it gives way to
    /// the text colour.
    var accent: Color {
        readable(customAccent ?? (lightTile ? Color(red: 0.68, green: 0.15, blue: 0.10) : DockMetrics.accentOnBlack))
    }
    /// Only an accent picked by the person: system widgets keep their own colours otherwise.
    var customAccent: Color? { UkishimaWidgetPalette.accent(style.accent) }
    /// Text on the accent, as in today's date on its capsule.
    var onAccent: Color { accent.ukishimaLuminance > 0.18 ? Color(white: 0.08) : .white }

    /// `color` if it stands out from the tile by at least 3:1, the contrast
    /// for marks and large text; otherwise the tile's text colour.
    func readable(_ color: Color) -> Color {
        let own = color.ukishimaLuminance
        let contrast = (max(own, tileLuminance) + 0.05) / (min(own, tileLuminance) + 0.05)
        return contrast >= 3 ? color : (lightTile ? Color(white: 0.08) : .white)
    }

    /// Whether symbols keep their own colours, as the sun yellow and the cloud white.
    var colorfulSymbols: Bool { (style.iconStyle ?? "color") == "color" }

    /// A symbol's colour: its own, the accent, or the text colour, as chosen.
    func symbolColor(_ own: Color) -> Color {
        switch style.iconStyle {
        case "accent": return accent
        case "mono": return lightTile ? Color(white: 0.08) : .white
        default: return readable(own)
        }
    }

    func on(light: Bool, luminance: Double) -> DockWidgetLook {
        var look = self
        look.lightTile = light
        look.tileLuminance = luminance
        return look
    }
}

private struct DockWidgetLookKey: EnvironmentKey { static let defaultValue = DockWidgetLook() }

extension EnvironmentValues {
    var dockWidgetLook: DockWidgetLook {
        get { self[DockWidgetLookKey.self] }
        set { self[DockWidgetLookKey.self] = newValue }
    }
}

/// The widgets Ukishima brings: what each is for, for Ichiba.
enum UkishimaBuiltInWidgets {
    static let descriptions: [String: String] = [
        "clock": "Die Uhrzeit, in breit mit Datum. Auf Wunsch mit Sekunden.",
        "clock.minimal": "Schlanke Ziffern in fester Breite, sonst nichts.",
        "clock.matrix": "Die Uhrzeit aus einem Raster leuchtender Punkte, wie eine alte LED-Anzeige.",
        "clock.segment": "Eine Siebensegmentanzeige mit Neon-Leuchten. Die Farbe folgt der Akzentfarbe.",
        "flipclock": "Stunden und Minuten auf zwei Karten, wie eine Klappuhr.",
        "analogclock": "Ein rundes Zifferblatt mit Strichen und Sekundenzeiger, hell oder im Hintergrundton.",
        "analogclock.modern": "Ein dunkles Zifferblatt mit 12, 3, 6 und 9.",
        "analogclock.classic": "Ein helles Zifferblatt mit allen zwölf Ziffern und Minutenstrichen.",
        "agenda": "Der nächste Termin und wie viele heute noch kommen. Ein Klick zeigt alle.",
        "month": "Die Woche mit dem heutigen Tag und die nächsten Termine daneben.",
        "year": "Das Jahr als Punkte, einer pro Tag, mit den Tagen, die noch bleiben.",
        "date": "Wochentag, Tag und Monat wie auf einem Abreißkalender.",
        "events": "Die nächsten Termine mit Farbe und Uhrzeit, ohne Datum.",
        "upcoming": "Das heutige Datum und daneben die nächsten Termine.",
        "daybrowser": "Die Termine eines Tages. Mit den Pfeilen blätterst du durch die Tage.",
        "minimonth": "Der Monat als Raster mit dem heutigen Tag. In kleinen Docks die Wochen um heute.",
        "monthdots": "Der Monat als Punkte, einer pro Tag, mit den Tagen, die noch bleiben.",
        "divider": "Eine feine Linie zwischen Widgets, um sie zu gruppieren. Beliebig oft einsetzbar.",
        "spacer": "Eine Lücke zwischen Widgets. Beliebig oft einsetzbar.",
        "music.vinyl": "Die Platte dreht sich, solange Musik läuft; der Tonarm schwenkt beim Abspielen auf.",
        "music.tape": "Eine Kassette mit dem Titel auf dem Etikett; das Band wandert von Spule zu Spule.",
        "music.coverplayer": "Das Cover läuft in seine eigene Farbe aus, daneben Titel und Tasten.",
        "music.compact": "Cover, Titel und Fortschritt. Die Tasten erscheinen, wenn du darauf zeigst.",
        "music.cover": "Nur das Cover mit einer feinen Fortschrittslinie. Zeigen blendet Abspielen ein.",
        "weather": "Temperatur und Wetterlage für deinen Ort. In breit auch in Worten.",
        "weather.forecast": "Das Wetter jetzt und in den nächsten Stunden.",
        "weather.details": "Gefühlte Temperatur, Luftfeuchte und Wind.",
        "weather.sun": "Sonnenaufgang, Sonnenuntergang und die Regenwahrscheinlichkeit für heute.",
        "weather.horizon": "Der Himmel gerade: Tag, Dämmerung oder Nacht, mit der Sonne auf ihrer Bahn.",
        "weather.temp": "Nur die Temperatur, groß auf einer kleinen Kachel.",
        "weather.symbol": "Nur die Wetterlage als Symbol.",
        "weather.wind": "Die Windgeschwindigkeit in km/h.",
        "weather.humidity": "Die Luftfeuchte in Prozent.",
        "music": "Was gerade läuft, mit Cover, Fortschritt und Steuerung.",
        "timer": "Ein Fokus-Timer mit 25 Minuten, Pause und Stopp.",
        "cpu": "Die Auslastung des Prozessors als Ring.",
        "cpu.chart": "Die Auslastung des Prozessors der letzten Minute als Kurve.",
        "ram": "Der belegte Arbeitsspeicher als Ring.",
        "ram.chart": "Der belegte Arbeitsspeicher der letzten Minute als Kurve.",
        "battery": "Der Akkustand als Ring, mit Blitz beim Laden.",
        "disk": "Wie viel Platz auf dem Startvolume frei ist.",
        "network": "Wie schnell gerade geladen und gesendet wird.",
    ]

    /// Looks a widget comes in, beyond colours: where the choice is kept, and each choice.
    static func variants(_ id: String) -> (key: WritableKeyPath<UkishimaWidgetStyle, String?>, fallback: String,
                                         choices: [(value: String, title: String)])? {
        let id = UkishimaWidgetID.base(id)
        switch id {
        case "clock":
            return (\.clockFace, "standard", [("standard", "Standard"), ("minimal", "Minimal"),
                                               ("matrix", "Matrix"), ("segment", "Segmente")])
        case "analogclock":
            return (\.dialStyle, "minimal", [("minimal", "Minimal"), ("modern", "Modern"), ("classic", "Klassisch")])
        default:
            return nil
        }
    }

    /// Widgets with symbols whose colours can be chosen.
    static func hasSymbols(_ id: String) -> Bool {
        let id = UkishimaWidgetID.base(id)
        return id.hasPrefix("weather") || ["cpu", "ram", "battery", "disk"].contains(id)
    }

    /// Calendar widgets that can warn before an event.
    static func hasEventAlert(_ id: String) -> Bool {
        let id = UkishimaWidgetID.base(id)
        return ["agenda", "upcoming", "events", "month", "daybrowser", "minimonth", "date"].contains(id)
    }

    /// The options a widget offers beyond colours.
    static func options(_ id: String) -> [(key: WritableKeyPath<UkishimaWidgetStyle, Bool?>, title: String, fallback: Bool)] {
        let id = UkishimaWidgetID.base(id)
        switch id {
        case "clock", "clock.minimal", "clock.matrix", "clock.segment": return [(\.seconds, "Sekunden anzeigen", false)]
        case "analogclock": return [(\.lightFace, "Helles Zifferblatt", true)]
        case "music": return [(\.coverTint, "Coverfarbe als Hintergrund", true)]
        case "music.vinyl", "music.tape", "music.compact": return [(\.coverTint, "Coverfarbe als Hintergrund", false)]
        case "weather", "weather.forecast": return [(\.weatherTint, "Farbe des Himmels als Hintergrund", false)]
        case _ where hasEventAlert(id):
            return [(\.eventAlert, "Termine anzeigen: 5 Min. vorher gelb, ab Beginn rot", true),
                    (\.eventBlink, "Beim Start blinken", false)]
        default: return []
        }
    }
}
