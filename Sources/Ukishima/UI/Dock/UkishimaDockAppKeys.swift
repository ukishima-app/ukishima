// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Carbon.HIToolbox
import Combine

/// The app in front, which the left part of the toolbar follows. Ukishima
/// itself never counts: a click on the dock leaves the last app in charge.
@MainActor
final class UkishimaFrontmostApp: ObservableObject {
    static let shared = UkishimaFrontmostApp()

    struct Info: Equatable {
        let bundleID: String
        let name: String
        let icon: NSImage

        static func == (a: Info, b: Info) -> Bool { a.bundleID == b.bundleID }
    }

    @Published private(set) var app: Info?
    var bundleID: String? { app?.bundleID }

    private var observer: NSObjectProtocol?

    private init() {
        take(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.take(app) }
        }
    }

    private func take(_ running: NSRunningApplication?) {
        guard let running, let id = running.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              running.activationPolicy == .regular else { return }
        let name = running.localizedName ?? id
        let icon = running.icon ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
        app = Info(bundleID: id, name: name, icon: icon)
    }
}

/// A key for one app: a shortcut it already has, pressed for the user.
struct UkishimaAppKey: Identifiable {
    enum Stroke {
        /// A character, found on whatever keyboard layout is active.
        case character(String, CGEventFlags)
        /// A key that is the same on every layout, as the arrows.
        case key(CGKeyCode, CGEventFlags)
        /// A media key.
        case media(Int32)
    }

    let title: String
    let symbol: String
    let stroke: Stroke
    var id: String { title }

    func perform() { Self.post(stroke) }

    /// Posted to the session, so it reaches the app in front; the dock never
    /// takes the focus, so that is still the app the keys belong to.
    static func post(_ stroke: Stroke) {
        let code: CGKeyCode
        var flags: CGEventFlags
        switch stroke {
        case .media(let type):
            UkishimaDockTool.postAux(type)
            return
        case .key(let keyCode, let modifiers):
            code = keyCode
            flags = modifiers
        case .character(let character, let modifiers):
            guard let stroke = MouseNavigationKeys.keyStroke(for: character, command: modifiers.contains(.maskCommand))
            else { return }
            code = stroke.keyCode
            flags = modifiers
            if stroke.needsShift { flags.insert(.maskShift) }
        }
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }
}

extension CGEventFlags {
    static let command = CGEventFlags.maskCommand
    static let shift = CGEventFlags.maskShift
    static let option = CGEventFlags.maskAlternate
    static let control = CGEventFlags.maskControl
}

/// Which keys each app gets. Only shortcuts the apps ship with, and none
/// that need a bracket, since many keyboards type those only with Option.
enum UkishimaAppKeys {
    private typealias K = UkishimaAppKey

    static func keys(for bundleID: String?) -> [UkishimaAppKey] {
        guard let bundleID else { return [] }
        if let keys = catalog[bundleID] { return keys }
        // Every Chromium and Firefox build shares the browser keys.
        if browsers.contains(where: { bundleID.hasPrefix($0) }) { return browser }
        return []
    }

    /// Apps with keys of their own, by name, for the settings.
    static let supportedApps = ["Safari", "Chrome", "Firefox", "Finder", "Mail", "Notizen", "Kalender", "Musik",
                                "Spotify", "Vorschau", "Pages", "TextEdit", "Word", "Terminal", "Xcode",
                                "Visual Studio Code", "Figma"]

    private static let browsers = ["com.google.Chrome", "org.mozilla.firefox", "company.thebrowser.Browser",
                                   "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi"]

    private static let browser: [K] = [
        K(title: "Zurück", symbol: "chevron.left", stroke: .key(CGKeyCode(kVK_LeftArrow), .command)),
        K(title: "Vor", symbol: "chevron.right", stroke: .key(CGKeyCode(kVK_RightArrow), .command)),
        K(title: "Neu laden", symbol: "arrow.clockwise", stroke: .character("r", .command)),
        K(title: "Neuer Tab", symbol: "plus.square.on.square", stroke: .character("t", .command)),
        K(title: "Suchen", symbol: "text.magnifyingglass", stroke: .character("f", .command)),
    ]

    private static let media: [K] = [
        K(title: "Zurück", symbol: "backward.fill", stroke: .media(18)),
        K(title: "Wiedergabe", symbol: "playpause.fill", stroke: .media(16)),
        K(title: "Weiter", symbol: "forward.fill", stroke: .media(17)),
    ]

    private static let writing: [K] = [
        K(title: "Fett", symbol: "bold", stroke: .character("b", .command)),
        K(title: "Kursiv", symbol: "italic", stroke: .character("i", .command)),
        K(title: "Unterstrichen", symbol: "underline", stroke: .character("u", .command)),
        K(title: "Schrift", symbol: "textformat", stroke: .character("t", .command)),
    ]

    private static let terminal: [K] = [
        K(title: "Neuer Tab", symbol: "plus.square.on.square", stroke: .character("t", .command)),
        K(title: "Neues Fenster", symbol: "macwindow.badge.plus", stroke: .character("n", .command)),
        K(title: "Leeren", symbol: "eraser", stroke: .character("k", .command)),
        K(title: "Suchen", symbol: "text.magnifyingglass", stroke: .character("f", .command)),
    ]

    private static let catalog: [String: [K]] = [
        "com.apple.Safari": [
            K(title: "Zurück", symbol: "chevron.left", stroke: .key(CGKeyCode(kVK_LeftArrow), .command)),
            K(title: "Vor", symbol: "chevron.right", stroke: .key(CGKeyCode(kVK_RightArrow), .command)),
            K(title: "Neu laden", symbol: "arrow.clockwise", stroke: .character("r", .command)),
            K(title: "Neuer Tab", symbol: "plus.square.on.square", stroke: .character("t", .command)),
            K(title: "Seitenleiste", symbol: "sidebar.left", stroke: .character("l", [.command, .shift])),
            K(title: "Reader", symbol: "doc.plaintext", stroke: .character("r", [.command, .shift])),
        ],
        "com.apple.finder": [
            K(title: "Übergeordneter Ordner", symbol: "arrow.up", stroke: .key(CGKeyCode(kVK_UpArrow), .command)),
            K(title: "Neuer Ordner", symbol: "folder.badge.plus", stroke: .character("n", [.command, .shift])),
            K(title: "Übersicht", symbol: "eye", stroke: .character("y", .command)),
            K(title: "Informationen", symbol: "info.circle", stroke: .character("i", .command)),
            K(title: "Neues Fenster", symbol: "macwindow.badge.plus", stroke: .character("n", .command)),
        ],
        "com.apple.mail": [
            K(title: "Neue E-Mail", symbol: "square.and.pencil", stroke: .character("n", .command)),
            K(title: "Antworten", symbol: "arrowshape.turn.up.left", stroke: .character("r", .command)),
            K(title: "Allen antworten", symbol: "arrowshape.turn.up.left.2", stroke: .character("r", [.command, .shift])),
            K(title: "Weiterleiten", symbol: "arrowshape.turn.up.right", stroke: .character("f", [.command, .shift])),
            K(title: "Archivieren", symbol: "archivebox", stroke: .character("a", [.command, .control])),
        ],
        "com.apple.Notes": [
            K(title: "Neue Notiz", symbol: "square.and.pencil", stroke: .character("n", .command)),
            K(title: "Checkliste", symbol: "checklist", stroke: .character("l", [.command, .shift])),
            K(title: "Tabelle", symbol: "tablecells", stroke: .character("t", [.command, .option])),
            K(title: "Fett", symbol: "bold", stroke: .character("b", .command)),
        ],
        "com.apple.iCal": [
            K(title: "Neues Ereignis", symbol: "calendar.badge.plus", stroke: .character("n", .command)),
            K(title: "Heute", symbol: "smallcircle.filled.circle", stroke: .character("t", .command)),
            K(title: "Tag", symbol: "1.square", stroke: .character("1", .command)),
            K(title: "Woche", symbol: "7.square", stroke: .character("2", .command)),
            K(title: "Monat", symbol: "calendar", stroke: .character("3", .command)),
        ],
        "com.apple.Music": media,
        "com.spotify.client": media,
        "com.apple.Preview": [
            K(title: "Vergrößern", symbol: "plus.magnifyingglass", stroke: .character("+", .command)),
            K(title: "Verkleinern", symbol: "minus.magnifyingglass", stroke: .character("-", .command)),
            K(title: "Links drehen", symbol: "rotate.left", stroke: .character("l", .command)),
            K(title: "Markierung", symbol: "pencil.tip.crop.circle", stroke: .character("a", [.command, .shift])),
        ],
        "com.apple.iWork.Pages": writing,
        "com.apple.TextEdit": writing,
        "com.microsoft.Word": Array(writing.prefix(3)),
        "com.apple.Terminal": terminal,
        "com.googlecode.iterm2": terminal,
        "com.apple.dt.Xcode": [
            K(title: "Erstellen", symbol: "hammer", stroke: .character("b", .command)),
            K(title: "Ausführen", symbol: "play.fill", stroke: .character("r", .command)),
            K(title: "Stoppen", symbol: "stop.fill", stroke: .character(".", .command)),
            K(title: "Bereinigen", symbol: "trash", stroke: .character("k", [.command, .shift])),
        ],
        "com.microsoft.VSCode": [
            K(title: "Befehle", symbol: "command", stroke: .character("p", [.command, .shift])),
            K(title: "Datei öffnen", symbol: "doc.text.magnifyingglass", stroke: .character("p", .command)),
            K(title: "Seitenleiste", symbol: "sidebar.left", stroke: .character("b", .command)),
            K(title: "Panel", symbol: "rectangle.bottomthird.inset.filled", stroke: .character("j", .command)),
        ],
        "com.figma.Desktop": [
            K(title: "Widerrufen", symbol: "arrow.uturn.backward", stroke: .character("z", .command)),
            K(title: "Wiederholen", symbol: "arrow.uturn.forward", stroke: .character("z", [.command, .shift])),
            K(title: "Alles zeigen", symbol: "arrow.up.left.and.arrow.down.right", stroke: .character("1", .shift)),
            K(title: "Kommentar", symbol: "bubble.left", stroke: .character("c", [])),
        ],
    ]
}
