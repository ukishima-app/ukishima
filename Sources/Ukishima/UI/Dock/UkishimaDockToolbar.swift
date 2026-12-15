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
/// front on the left, the chosen system keys on the right. When they do not
/// all fit, the strip keeps the keys on the far right and a fold key; the fold
/// key opens all system keys across the strip, a cross closes them again.
struct UkishimaDockToolbar: View {
    let icon: CGFloat
    /// Width of the dock row below; nil until it has been measured.
    let width: CGFloat?
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @ObservedObject private var front = UkishimaFrontmostApp.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    private static let gap: CGFloat = 6
    private static let inset: CGFloat = 4

    var body: some View {
        let height = max(24, (icon * 0.42).rounded())
        let plan = plan(height: height)
        HStack(spacing: Self.gap) {
            if expanded && plan.folds {
                key(symbol: "xmark", title: "Schließen", height: height) { fold(false) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.gap) { systemKeys(settings.toolbarTools, height: height) }
                }
                .scrollDisabled(plan.allFit)
                .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                if let app = front.app, settings.toolbarAppKeys {
                    UkishimaDockContextChip(app: app, height: height, named: plan.named)
                    ForEach(plan.appKeys) { key in
                        UkishimaDockKey(symbol: key.symbol, title: key.title, height: height, repeats: false) { key.perform() }
                    }
                }
                Spacer(minLength: 0)
                if plan.folds {
                    key(symbol: "chevron.left", title: "Alle Tasten zeigen", height: height) { fold(true) }
                }
                systemKeys(Array(settings.toolbarTools.suffix(plan.shownTools)), height: height)
            }
        }
        .padding(Self.inset)
        .frame(width: width)
        .background(RoundedRectangle(cornerRadius: height * 0.3 + Self.inset, style: .continuous)
            .fill(Color.black.opacity(0.32)))
        .animation(.easeOut(duration: 0.18), value: front.bundleID)
        .onChange(of: front.bundleID) { _, _ in if expanded { fold(false) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Werkzeugleiste")
    }

    private func fold(_ open: Bool) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) {
            expanded = open
        }
    }

    private func key(symbol: String, title: String, height: CGFloat, action: @escaping () -> Void) -> some View {
        UkishimaDockKey(symbol: symbol, title: title, height: height, repeats: false, action: action)
    }

    @ViewBuilder private func systemKeys(_ tools: [UkishimaDockTool], height: CGFloat) -> some View {
        ForEach(tools) { tool in
            UkishimaDockKey(symbol: tool.symbol, title: tool.title, height: height, repeats: tool.repeats) { tool.perform() }
        }
    }

    /// What fits: first the app name goes, then system keys from the left
    /// behind the fold key, then app keys from the right.
    private struct Plan {
        var named = true
        var appKeys: [UkishimaAppKey] = []
        var shownTools = 0
        var folds = false
        var allFit = true
    }

    private func plan(height: CGFloat) -> Plan {
        let tools = settings.toolbarTools.count
        let appKeys = settings.toolbarAppKeys ? UkishimaAppKeys.keys(for: front.bundleID) : []
        guard let width else { return Plan(named: true, appKeys: appKeys, shownTools: tools) }
        let key = height * 1.5, gap = Self.gap
        let room = width - 2 * Self.inset
        func keys(_ n: Int) -> CGFloat { n > 0 ? CGFloat(n) * key + CGFloat(n - 1) * gap : 0 }
        // The app chip: its icon, and the name when it shows.
        var chip: CGFloat = 0, name: CGFloat = 0
        if settings.toolbarAppKeys, let app = front.app {
            chip = height * 0.8 + 8 + gap
            let font = NSFont.systemFont(ofSize: height * 0.4, weight: .medium)
            name = ceil((app.name as NSString).size(withAttributes: [.font: font]).width) + 6
        }
        func left(_ n: Int, named: Bool) -> CGFloat { chip + (named ? name : 0) + (n > 0 ? keys(n) + gap : 0) }
        let spare: CGFloat = 12
        var plan = Plan(appKeys: appKeys, shownTools: tools)
        plan.allFit = keys(tools) + key + gap <= room
        if left(appKeys.count, named: true) + spare + keys(tools) <= room { return plan }
        plan.named = false
        if left(appKeys.count, named: false) + spare + keys(tools) <= room { return plan }
        // Not all system keys fit: the fold key takes a slot, the keys on the right stay.
        plan.folds = true
        let foldKey = key + gap
        for shown in stride(from: tools - 1, through: 0, by: -1)
            where left(appKeys.count, named: false) + spare + foldKey + keys(shown) <= room {
            plan.shownTools = shown
            return plan
        }
        // Still too tight: app keys give way from the right.
        plan.shownTools = 0
        var count = appKeys.count
        while count > 0, left(count, named: false) + spare + foldKey > room { count -= 1 }
        plan.appKeys = Array(appKeys.prefix(count))
        return plan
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
        .dockTooltip(title)
        .accessibilityLabel(title)
    }
}

/// The dock key for the toolbar on this display. Beside apps it folds the
/// toolbar above the dock away and brings it back; in a dock of widgets only
/// it swaps the widgets for the toolbar and back.
struct UkishimaDockToolbarToggle: View {
    let display: String
    let widgetsOnly: Bool
    @ObservedObject private var settings = UkishimaDockSettings.shared
    @Environment(\.dockIcon) private var icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = settings.toolbarIsOn(display, widgetsOnly: widgetsOnly)
        let symbol = widgetsOnly ? (on ? "widget.small" : "keyboard") : (on ? "keyboard.chevron.compact.down" : "keyboard")
        let title = widgetsOnly ? (on ? "Widgets zeigen" : "Werkzeugleiste zeigen")
            : (on ? "Werkzeugleiste ausblenden" : "Werkzeugleiste einblenden")
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) {
                settings.toggleToolbar(display, widgetsOnly: widgetsOnly)
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: icon * 0.4, weight: .medium))
                .foregroundStyle(DockMetrics.ink)
                .frame(width: icon, height: icon)
                .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(DockMetrics.tile))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(DockPressStyle())
        .dockTooltip(title)
        .accessibilityLabel(title)
    }
}
