// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The keys the toolbar above the dock can hold: system actions and the
/// keys a Mac's function row has.
enum UkishimaDockTool: String, CaseIterable, Identifiable {
    case screenshot, colorPicker, darkMode, keepAwake, missionControl, launcher, spotlight, emoji
    case desktopIcons, hiddenFiles, screenSaver, lockScreen, displayOff
    case brightnessDown, brightnessUp, keyboardDown, keyboardUp
    case previousTrack, playPause, nextTrack, mute, volumeDown, volumeUp

    var id: String { rawValue }

    static let defaults: [UkishimaDockTool] = [.screenshot, .darkMode, .missionControl, .brightnessDown, .brightnessUp,
                                               .playPause, .mute, .volumeDown, .volumeUp, .lockScreen]

    var title: String {
        switch self {
        case .screenshot: return "Bildschirmfoto"
        case .colorPicker: return "Farbpipette"
        case .darkMode: return "Dunkelmodus"
        case .keepAwake: return "Wach halten"
        case .missionControl: return "Mission Control"
        case .launcher: return "Launcher"
        case .spotlight: return "Spotlight"
        case .emoji: return "Emoji & Symbole"
        case .desktopIcons: return "Schreibtisch-Symbole"
        case .hiddenFiles: return "Versteckte Dateien"
        case .screenSaver: return "Bildschirmschoner"
        case .lockScreen: return "Sperren"
        case .displayOff: return "Bildschirm aus"
        case .brightnessDown: return "Heller −"
        case .brightnessUp: return "Heller +"
        case .keyboardDown: return "Tastaturlicht −"
        case .keyboardUp: return "Tastaturlicht +"
        case .previousTrack: return "Zurück"
        case .playPause: return "Wiedergabe"
        case .nextTrack: return "Weiter"
        case .mute: return "Ton aus"
        case .volumeDown: return "Leiser"
        case .volumeUp: return "Lauter"
        }
    }

    var symbol: String {
        switch self {
        case .screenshot: return "camera"
        case .colorPicker: return "eyedropper"
        case .darkMode: return "circle.lefthalf.filled"
        case .keepAwake: return "cup.and.saucer"
        case .missionControl: return "rectangle.3.group"
        case .launcher: return "square.grid.3x3"
        case .spotlight: return "magnifyingglass"
        case .emoji: return "face.smiling"
        case .desktopIcons: return "menubar.dock.rectangle"
        case .hiddenFiles: return "eye.slash"
        case .screenSaver: return "sparkles.tv"
        case .lockScreen: return "lock"
        case .displayOff: return "moon.zzz"
        case .brightnessDown: return "sun.min"
        case .brightnessUp: return "sun.max"
        case .keyboardDown: return "light.min"
        case .keyboardUp: return "light.max"
        case .previousTrack: return "backward.fill"
        case .playPause: return "playpause.fill"
        case .nextTrack: return "forward.fill"
        case .mute: return "speaker.slash"
        case .volumeDown: return "speaker.wave.1"
        case .volumeUp: return "speaker.wave.3"
        }
    }

    /// The function-row key it stands for, posted as the system would.
    var auxKey: Int32? {
        switch self {
        case .volumeUp: return 0
        case .volumeDown: return 1
        case .brightnessUp: return 2
        case .brightnessDown: return 3
        case .mute: return 7
        case .playPause: return 16
        case .nextTrack: return 17
        case .previousTrack: return 18
        case .keyboardUp: return 21
        case .keyboardDown: return 22
        default: return nil
        }
    }

    /// Keys that are pressed again and again, as volume and brightness.
    var repeats: Bool {
        switch self {
        case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown, .keyboardUp, .keyboardDown: return true
        default: return false
        }
    }

    @MainActor
    func perform() {
        if let key = auxKey {
            Self.postAux(key)
            return
        }
        switch self {
        case .launcher:
            UkishimaLauncherController.shared.toggle()
            return
        case .spotlight:
            UkishimaAppKey.post(.character(" ", [.command]))
            return
        case .emoji:
            UkishimaAppKey.post(.character(" ", [.control, .command]))
            return
        default: break
        }
        // A beat for the dock's click to finish before anything captures the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                switch self {
                case .screenshot: ScreenshotService.shared.capture()
                case .colorPicker: ColorSamplerService.shared.pick()
                case .darkMode: QuickTogglesService.shared.toggleDarkMode()
                case .keepAwake: KeepAwakeManager.shared.toggle()
                case .desktopIcons: QuickTogglesService.shared.toggleDesktopIcons()
                case .hiddenFiles: QuickTogglesService.shared.toggleHiddenFiles()
                case .screenSaver: QuickTogglesService.shared.startScreenSaver()
                case .lockScreen: QuickTogglesService.shared.lockScreen()
                case .displayOff: QuickTogglesService.shared.turnDisplayOff()
                case .missionControl:
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
                default: break
                }
            }
        }
    }

    /// A media or function-row key, pressed and let go.
    static func postAux(_ type: Int32) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (Int(type) << 16) | ((down ? 0xA : 0xB) << 8)
            guard let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                                 context: nil, subtype: 8, data1: data1, data2: -1) else { continue }
            event.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// A strip of keys above the dock, as wide as the dock: keys for the app in
/// front on the left, the chosen system keys on the right.
struct UkishimaDockToolbar: View {
    let icon: CGFloat
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var front = UkishimaFrontmostApp.shared

    var body: some View {
        let height = max(24, (icon * 0.42).rounded())
        let appKeys = settings.toolbarAppKeys ? UkishimaAppKeys.keys(for: front.bundleID) : []
        // The widest row that fits the dock: app name and keys, then the keys
        // without the name, then the system keys alone, squeezed if they must.
        ViewThatFits(in: .horizontal) {
            row(height: height, appKeys: appKeys, named: true)
            row(height: height, appKeys: appKeys, named: false)
            row(height: height, appKeys: [], named: false)
            systemKeys(height: height, flexible: true)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: height * 0.3 + 4, style: .continuous)
            .fill(Color.black.opacity(0.32)))
        .animation(.easeOut(duration: 0.18), value: front.bundleID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Werkzeugleiste")
    }

    private func row(height: CGFloat, appKeys: [UkishimaAppKey], named: Bool) -> some View {
        HStack(spacing: 6) {
            if settings.toolbarAppKeys, let app = front.app {
                UkishimaDockContextChip(app: app, height: height, named: named)
                ForEach(appKeys) { key in
                    UkishimaDockKey(symbol: key.symbol, title: key.title, height: height, repeats: false) { key.perform() }
                }
            }
            Spacer(minLength: 12)
            systemKeys(height: height, flexible: false)
        }
    }

    private func systemKeys(height: CGFloat, flexible: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(settings.toolbarTools) { tool in
                UkishimaDockKey(symbol: tool.symbol, title: tool.title, height: height, repeats: tool.repeats,
                                flexible: flexible) { tool.perform() }
            }
        }
    }
}

/// The app the keys on the left belong to, so it is clear why they change.
private struct UkishimaDockContextChip: View {
    let app: UkishimaFrontmostApp.Info
    let height: CGFloat
    let named: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: height * 0.8, height: height * 0.8)
            if named {
                Text(app.name)
                    .font(.system(size: height * 0.4, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 4)
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tasten für \(app.name)")
    }
}

/// One key of the strip.
struct UkishimaDockKey: View {
    let symbol: String
    let title: String
    let height: CGFloat
    let repeats: Bool
    var flexible = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: height * 0.46, weight: .medium))
                .foregroundStyle(.white)
                .frame(minWidth: flexible ? height * 0.9 : height * 1.5, maxWidth: height * 1.5)
                .frame(height: height)
                .background(RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.2 : 0.12)))
                .contentShape(RoundedRectangle(cornerRadius: height * 0.3, style: .continuous))
        }
        .buttonStyle(DockPressStyle())
        .buttonRepeatBehavior(repeats ? .enabled : .disabled)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The dock key that folds the toolbar away and brings it back.
struct UkishimaDockToolbarToggle: View {
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @Environment(\.dockIcon) private var icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = !settings.toolbarHidden
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) {
                settings.toolbarHidden.toggle()
            }
        } label: {
            Image(systemName: shown ? "keyboard.chevron.compact.down" : "keyboard")
                .font(.system(size: icon * 0.4, weight: .medium))
                .foregroundStyle(DockMetrics.ink)
                .frame(width: icon, height: icon)
                .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(DockMetrics.tile))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(DockPressStyle())
        .help(shown ? "Werkzeugleiste ausblenden" : "Werkzeugleiste einblenden")
        .accessibilityLabel(shown ? "Werkzeugleiste ausblenden" : "Werkzeugleiste einblenden")
    }
}
