// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The keys the toolbar above the dock can hold: system actions and the
/// keys a Mac's function row has.
enum UkishimaDockTool: String, CaseIterable, Identifiable {
    case screenshot, colorPicker, darkMode, keepAwake, missionControl, lockScreen, displayOff
    case brightnessDown, brightnessUp, keyboardDown, keyboardUp, mute, volumeDown, volumeUp

    var id: String { rawValue }

    static let defaults: [UkishimaDockTool] = [.screenshot, .darkMode, .missionControl, .brightnessDown, .brightnessUp,
                                               .mute, .volumeDown, .volumeUp, .lockScreen]

    var title: String {
        switch self {
        case .screenshot: return "Bildschirmfoto"
        case .colorPicker: return "Farbpipette"
        case .darkMode: return "Dunkelmodus"
        case .keepAwake: return "Wach halten"
        case .missionControl: return "Mission Control"
        case .lockScreen: return "Sperren"
        case .displayOff: return "Bildschirm aus"
        case .brightnessDown: return "Heller −"
        case .brightnessUp: return "Heller +"
        case .keyboardDown: return "Tastaturlicht −"
        case .keyboardUp: return "Tastaturlicht +"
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
        case .lockScreen: return "lock"
        case .displayOff: return "moon.zzz"
        case .brightnessDown: return "sun.min"
        case .brightnessUp: return "sun.max"
        case .keyboardDown: return "light.min"
        case .keyboardUp: return "light.max"
        case .mute: return "speaker.slash"
        case .volumeDown: return "speaker.wave.1"
        case .volumeUp: return "speaker.wave.3"
        }
    }

    /// The function-row key it stands for, posted as the system would.
    private var auxKey: Int32? {
        switch self {
        case .volumeUp: return 0
        case .volumeDown: return 1
        case .brightnessUp: return 2
        case .brightnessDown: return 3
        case .mute: return 7
        case .keyboardUp: return 21
        case .keyboardDown: return 22
        default: return nil
        }
    }

    /// Keys that are pressed again and again, as volume and brightness.
    var repeats: Bool { auxKey != nil && self != .mute }

    @MainActor
    func perform() {
        if let key = auxKey {
            Self.post(key, down: true)
            Self.post(key, down: false)
            return
        }
        // A beat for the dock's click to finish before anything captures the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                switch self {
                case .screenshot: ScreenshotService.shared.capture()
                case .colorPicker: ColorSamplerService.shared.pick()
                case .darkMode: QuickTogglesService.shared.toggleDarkMode()
                case .keepAwake: KeepAwakeManager.shared.toggle()
                case .lockScreen: QuickTogglesService.shared.lockScreen()
                case .displayOff: QuickTogglesService.shared.turnDisplayOff()
                case .missionControl:
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
                default: break
                }
            }
        }
    }

    private static func post(_ type: Int32, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = (Int(type) << 16) | ((down ? 0xA : 0xB) << 8)
        guard let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                             context: nil, subtype: 8, data1: data1, data2: -1) else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}

/// A slim row of keys above the dock, like a function row.
struct UkishimaDockToolbar: View {
    let icon: CGFloat
    @ObservedObject private var settings = UkishimaDockSettings.shared

    var body: some View {
        let height = max(24, (icon * 0.42).rounded())
        HStack(spacing: 6) {
            ForEach(settings.toolbarTools) { tool in
                UkishimaDockToolKey(tool: tool, height: height)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Werkzeugleiste")
    }
}

private struct UkishimaDockToolKey: View {
    let tool: UkishimaDockTool
    let height: CGFloat
    @State private var hovering = false

    var body: some View {
        Button { tool.perform() } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: height * 0.46, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: height * 1.5, height: height)
                .background(RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.2 : 0.12)))
                .contentShape(RoundedRectangle(cornerRadius: height * 0.3, style: .continuous))
        }
        .buttonStyle(DockPressStyle())
        .buttonRepeatBehavior(tool.repeats ? .enabled : .disabled)
        .onHover { hovering = $0 }
        .help(tool.title)
        .accessibilityLabel(tool.title)
    }
}
