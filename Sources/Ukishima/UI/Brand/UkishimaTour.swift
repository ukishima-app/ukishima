// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The welcome tour: one step per part of Ukishima, each with a picture on
/// top, a short text below and, where it helps, a jump to the right settings.
/// On the first start it is also the setup: language, features, permissions.
enum UkishimaTourStep: Int, CaseIterable {
    case welcome, menuBar, island, dock, widgets, toolbar, ichiba, tools, features, permissions, done

    /// Steps that show a setup form in place of the picture and text.
    var isSetup: Bool { self == .features || self == .permissions }

    @MainActor var title: String {
        switch self {
        case .welcome: return tourText("Willkommen bei Ukishima", "Welcome to Ukishima")
        case .menuBar: return tourText("Das Panel in der Menüleiste", "The menu bar panel")
        case .island: return tourText("Dynamic Island in der Notch", "Dynamic Island in the notch")
        case .dock: return tourText("Das Ukishima-Dock", "The Ukishima dock")
        case .widgets: return tourText("Widgets nach deinem Geschmack", "Widgets the way you like them")
        case .toolbar: return tourText("Die Werkzeugleiste", "The toolbar")
        case .ichiba: return tourText("Das Ichiba", "The Ichiba")
        case .tools: return tourText("Werkzeuge für jeden Tag", "Tools for every day")
        case .features: return tourText("Funktionen", "Features")
        case .permissions: return tourText("Berechtigungen", "Permissions")
        case .done: return tourText("Alles bereit", "All set")
        }
    }

    @MainActor var text: String {
        switch self {
        case .welcome:
            return tourText("Ukishima ergänzt deinen Mac um Anzeigen in der Notch, ein eigenes Dock mit Widgets und viele kleine Werkzeuge. In ein paar Schritten siehst du, wo alles liegt.",
                     "Ukishima adds a live notch, a dock of its own with widgets and many small tools to your Mac. A few steps show you where everything is.")
        case .menuBar:
            return tourText("Ein Klick auf das Ukishima-Symbol oben rechts öffnet das Panel mit Lautstärke, Helligkeit, Systemwerten und deinen Werkzeugen. Unten im Panel liegen die Einstellungen.",
                     "Click the Ukishima icon at the top right to open the panel with volume, brightness, system stats and your tools. Settings are at the bottom of the panel.")
        case .island:
            return tourText("Rund um die Kamera zeigt Ukishima Timer, Musik und Hinweise. Fährst du mit der Maus darauf, öffnet sich die Insel mit mehr Inhalt.",
                     "Around the camera, Ukishima shows timers, music and alerts. Move the pointer onto it and the island opens with more.")
        case .dock:
            return tourText("Ein eigenes Dock für Apps und Widgets, an jedem Bildschirmrand und auf jedem Monitor. Größe, Glas und Verhalten stellst du in den Einstellungen ein.",
                     "A dock of its own for apps and widgets, on any screen edge and any display. Size, glass and behavior are in Settings.")
        case .widgets:
            return tourText("Uhren, Kalender, Wetter, Musik und Systemwerte ziehst du in die Leisten. Ein Klick auf ein Widget öffnet Farben, Varianten und Breite, auf Wunsch für jeden Monitor einzeln.",
                     "Drag clocks, calendars, weather, music and system stats into the bars. Click a widget for colors, variants and width, for each display if you like.")
        case .toolbar:
            return tourText("Über dem Dock kann eine zweite Reihe liegen: Bildschirmfoto, Farbpipette, Musiksteuerung und mehr, jeweils einen Klick entfernt.",
                     "A second row can sit above the dock: screenshot, color picker, music controls and more, one click away.")
        case .ichiba:
            return tourText("Ichiba (市場) heißt Markt. Hier findest du alle Widgets nach Kategorien und lädst neue Widgets und Erweiterungen dazu.",
                     "Ichiba (市場) means market. It lists every widget by category and lets you add new widgets and extensions.")
        case .tools:
            return tourText("Bildschirmfotos, Bildschirmaufnahmen, Zwischenablage, Fensteranordnung, Befehlsleiste und vieles mehr. Du entscheidest, welche Funktionen aktiv sind.",
                     "Screenshots, screen recording, clipboard, window layouts, a command bar and much more. You decide which features are on.")
        case .features:
            return tourText("Wähle, welche Funktionen Ukishima mitbringt.", "Choose the features Ukishima brings along.")
        case .permissions:
            return tourText("Einige Funktionen brauchen deine Erlaubnis. Ein Klick öffnet die passende Stelle in den Systemeinstellungen. Du kannst das auch später nachholen.",
                     "Some features need your permission. One click opens the right place in System Settings. You can also do this later.")
        case .done:
            return tourText("Diese Einführung findest du jederzeit wieder in den Einstellungen unter „Über“.",
                     "You can open this introduction again at any time in Settings under About.")
        }
    }

    /// The jump to the settings this step talks about, if there is one.
    @MainActor var actionTitle: String? {
        switch self {
        case .island: return tourText("Dynamic Island einrichten", "Set up Dynamic Island")
        case .dock: return tourText("Dock einrichten", "Set up the dock")
        case .widgets: return tourText("Widgets anordnen", "Arrange widgets")
        case .toolbar: return tourText("Werkzeugleiste einschalten", "Turn on the toolbar")
        case .ichiba: return tourText("Ichiba öffnen", "Open Ichiba")
        case .tools: return tourText("Funktionen auswählen", "Choose features")
        default: return nil
        }
    }

    @MainActor func runAction() {
        switch self {
        case .island:
            SettingsRouter.shared.page = .notch
            appDelegate()?.openSettingsWindow()
        case .dock, .toolbar:
            UkishimaDockSettingsRoute.open(tab: .layout)
        case .widgets:
            UkishimaDockSettingsRoute.open(tab: .widgets)
        case .ichiba:
            IchibaWindowController.shared.show()
        case .tools:
            SettingsRouter.shared.page = .features
            appDelegate()?.openSettingsWindow()
        default:
            break
        }
    }
}

/// German when the app is set to German, English for every other language.
@MainActor func tourText(_ german: String, _ english: String) -> String {
    L10n.shared.language == .de ? german : english
}

// MARK: - Window

struct UkishimaTourView: View {
    /// The first start: the tour also sets up language, features and permissions.
    var onboarding = false
    let finish: () -> Void

    /// Kept, so the setup resumes where it stopped: macOS restarts the app
    /// when Screen Recording is granted.
    @AppStorage("ukishimaTourStep") private var index = 0
    @State private var forward = true
    @State private var selectedFeatures = Set(AppFeature.allCases.filter(\.isAvailable))
    @State private var selectedPreset: FeaturePreset?
    @State private var bulkAddedFeatures: Set<AppFeature> = []
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var steps: [UkishimaTourStep] {
        onboarding ? UkishimaTourStep.allCases : UkishimaTourStep.allCases.filter { $0 != .features }
    }
    private var step: UkishimaTourStep { steps[min(max(0, index), steps.count - 1)] }

    private var setupPermissions: [AppPermission] {
        let needed = Set(selectedFeatures.flatMap(\.onboardingPermissions))
        return [.accessibility, .screenRecording].filter { needed.contains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if step.isSetup && onboarding {
                // A drawn banner keeps the setup forms in the tour's look.
                UkishimaTourStage(step: step, banner: true)
                    .frame(height: UkishimaTourStage.bannerHeight)
                    .clipped()
                setupForm
                    .frame(maxWidth: .infinity, minHeight: 200, idealHeight: 300, maxHeight: .infinity)
                    .id(step)
                    .transition(.opacity)
                dots
                    .padding(.top, 12)
            } else {
                UkishimaTourStage(step: step)
                    .frame(height: 360)
                    .clipped()
                    .id(step)
                    .transition(stageTransition)
                dots
                    .padding(.top, 18)
                textBlock
                Spacer(minLength: 20)
            }
            navigation
                .padding(28)
        }
        // 820 x 640 as the window's size (ideal), so long setup lists scroll
        // inside it; a taller window (the title bar on top) still gets paper, not a gap.
        .frame(width: 820)
        .frame(minHeight: 640, idealHeight: 640, maxHeight: .infinity)
        .background(UkishimaTourPaper())
        // The stage runs up under the transparent title bar.
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: index)
        .onAppear {
            if !steps.indices.contains(index) { index = 0 }
            if onboarding {
                let defaults = UserDefaults.standard
                let applied = defaults.bool(forKey: DefaultsKey.hasOnboarded)
                if !applied && selectedFeatures == FeaturePreset.essential.features { selectedPreset = .essential }
                // The setup explains the permissions itself; no floating guide on top.
                PermissionGuideOverlay.suppressed = true
            }
        }
        .onDisappear { if onboarding { PermissionGuideOverlay.suppressed = false } }
    }

    /// Title, text and the step's own action stay together as one block.
    private var textBlock: some View {
        VStack(spacing: 8) {
            Text(step.title)
                .font(.system(size: 24, weight: .bold))
            Text(step.text)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560)
            if step == .welcome && onboarding {
                Picker(l10n.s.obLanguageLabel, selection: $l10n.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .padding(.top, 12)
            } else if let action = step.actionTitle {
                Button(action) { step.runAction() }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
                    .padding(.top, 12)
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 28)
        .id(step)
        .transition(.opacity)
    }

    /// The setup forms of the first start, as they are in the core setup.
    @ViewBuilder
    private var setupForm: some View {
        ScrollView {
            if step == .features {
                PurposeStep(selectedFeatures: $selectedFeatures,
                            selectedPreset: $selectedPreset,
                            bulkAddedFeatures: $bulkAddedFeatures)
            } else {
                SelectedPermissionsStep(features: selectedFeatures, permissions: setupPermissions)
            }
        }
        .frame(maxWidth: 640)
    }

    private var stageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .opacity)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(steps, id: \.rawValue) { item in
                Capsule()
                    .fill(item == step ? Color.primary.opacity(0.75) : Color.primary.opacity(0.16))
                    .frame(width: item == step ? 18 : 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(tourText("Schritt \(index + 1) von \(steps.count)", "Step \(index + 1) of \(steps.count)"))
    }

    /// Room for the longest label, such as "Ukishima öffnen"; both buttons share it.
    private static let navWidth: CGFloat = 184

    private var navigation: some View {
        ZStack {
            HStack {
                Button { go(-1) } label: { Label(l10n.s.obBack, systemImage: "arrow.left") }
                    .buttonStyle(IchibaPillStyle(kind: .neutral, width: Self.navWidth))
                    .opacity(index == 0 ? 0 : 1)
                    .disabled(index == 0)
                Spacer()
                Button { step == .done ? done() : go(1) } label: {
                    if step == .done { Text(l10n.s.obStart) } else { Label(l10n.s.obContinue, systemImage: "arrow.right") }
                }
                .buttonStyle(IchibaPillStyle(kind: .primary, width: Self.navWidth))
                .keyboardShortcut(.defaultAction)
            }
            if !step.isSetup && step != .done {
                // In the first setup, skipping the tour still leads to features and permissions.
                Button(tourText("Tour überspringen", "Skip the tour")) { onboarding ? jump(to: .features) : done() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func go(_ delta: Int) {
        if delta > 0 && step == .features { applyFeatures() }
        let next = index + delta
        guard steps.indices.contains(next) else { return }
        forward = delta > 0
        index = next
    }

    private func jump(to target: UkishimaTourStep) {
        guard let at = steps.firstIndex(of: target) else { return }
        forward = true
        index = at
    }

    private func applyFeatures() {
        FeatureRuntime.shared.replaceAvailable(with: selectedFeatures,
                                               enabling: selectedPreset?.enableKeys ?? [],
                                               preservingEnableSettingsFor: bulkAddedFeatures)
    }

    private func done() {
        index = 0
        finish()
    }
}

/// Washi paper in light mode, night ink in dark mode.
struct UkishimaTourPaper: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        scheme == .dark ? Color(red: 0.11, green: 0.12, blue: 0.15) : IchibaStyle.washi
    }
}

// MARK: - Pictures

/// The stage is a fixed 820 x 360 pt strip. Each drawing fills it (cropped top
/// and bottom) and leaves a free area; the real interface sits on that area.
/// Positions below are measured on the drawings, in stage points.
private struct UkishimaTourStage: View {
    let step: UkishimaTourStep
    /// The slim strip above the setup forms.
    var banner = false
    static let bannerHeight: CGFloat = 170
    private var size: CGSize { CGSize(width: 820, height: banner ? Self.bannerHeight : 360) }

    private var drawing: UkishimaIllustration? {
        if banner {
            let own: UkishimaIllustration = step == .features ? .tourFeatures : .tourPermissions
            return own.image == nil ? .menuHeader : own
        }
        switch step {
        case .menuBar: return .tourMenuBar
        case .island: return .tourIsland
        case .dock: return .tourDock
        case .widgets: return .tourWidgets
        case .toolbar: return .tourToolbar
        case .tools: return .tourTools
        case .welcome, .done: return .splash
        case .ichiba: return .ichibaHeader
        case .permissions, .features: return nil
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            IchibaStyle.washi
            if let drawing {
                let inset: CGFloat = step == .ichiba ? 32 : 0
                UkishimaLineArt(art: drawing, fill: step != .ichiba)
                    .frame(width: size.width - inset * 2, height: size.height - inset * 2,
                           alignment: step == .welcome || step == .done ? .bottom : .center)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            }
            overlay
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private var overlay: some View {
        if banner { EmptyView() } else { stepOverlay }
    }

    @ViewBuilder
    private var stepOverlay: some View {
        switch step {
        case .welcome:
            HStack(spacing: 12) {
                BrandMark(width: 52, tint: Color(white: 0.03))
                Text("浮島")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color(white: 0.35))
            }
            .padding(.top, 52)
            .padding(.leading, 40)
            .accessibilityHidden(true)
        case .menuBar:
            // The panel opens just below the drawn hand, so the click stays visible.
            TourMenuPanel()
                .padding(.leading, 500)
                .padding(.top, 98)
        case .island:
            TourIslandPill()
                .frame(width: 380, height: 90)
                .position(x: 409, y: 182)
        case .dock:
            TourDockBar()
                .position(x: 410, y: 236)
        case .widgets:
            TourWidgets()
                .position(x: 410, y: 205)
        case .toolbar:
            TourDockBar(maxWidth: 700, showsToolbar: true)
                .position(x: 410, y: 244)
        case .tools:
            TourTools()
                .position(x: 420, y: 108)
        case .permissions:
            TourPermissions()
                .frame(width: size.width, height: size.height)
        case .ichiba, .done, .features:
            EmptyView()
        }
    }
}

/// The menu bar panel, built from the panel's own parts (header, section bar,
/// card, footer) at 70 %. The live panel is not embedded: its AppKit scroll
/// views re-layout inside this window and AppKit stops the app for it.
private struct TourMenuPanel: View {
    @ObservedObject private var l10n = L10n.shared
    private let scheme: ColorScheme = .light

    private var sections: [PanelSectionID] { Array(PanelLayout.order.prefix(6)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // The panel header at 70 %: mark on top, the drawing below it.
            ZStack(alignment: .top) {
                GeometryReader { proxy in
                    UkishimaLineArt(art: .menuHeader, strength: 0.75, fill: true)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                        .clipped()
                }
                BrandMark(width: 34, tint: Color(white: 0.03))
                    .frame(height: 20)
                    .padding(.top, 3)
            }
            .frame(height: 56)
            HStack(spacing: 2) {
                ForEach(Array(sections.enumerated()), id: \.offset) { item in
                    Image(systemName: item.element.symbolName)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .foregroundStyle(item.offset == 0 ? Color.accentColor : Color.secondary.opacity(0.86))
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(item.offset == 0 ? Color.white.opacity(0.9) : Color.clear))
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(PanelSurface.cardFill(for: scheme)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(PanelSurface.border(for: scheme), lineWidth: 0.6))
            VStack(alignment: .leading, spacing: 8) {
                Text(sections.first?.title(l10n.s) ?? "")
                    .font(.system(size: 10, weight: .semibold))
                ForEach([0.62, 0.38], id: \.self) { value in
                    Capsule().fill(Color.primary.opacity(0.1)).frame(height: 5)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in Capsule().fill(Color.accentColor).frame(width: proxy.size.width * value) }
                        }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(PanelSurface.cardFill(for: scheme)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(PanelSurface.border(for: scheme), lineWidth: 0.6))
            HStack(spacing: 6) {
                footer(l10n.s.panelSettings, "gearshape")
                footer(l10n.s.panelQuit, "power")
            }
        }
        .padding(9)
        .frame(width: 232)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(PanelSurface.baseFill(for: scheme)))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
        .environment(\.colorScheme, scheme)
        .accessibilityHidden(true)
    }

    private func footer(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 9, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(PanelSurface.cardFill(for: scheme)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(PanelSurface.border(for: scheme), lineWidth: 0.6))
    }
}

/// The open island with a timer running, sized to the pill in the drawing.
/// A still picture: the time does not count down.
private struct TourIslandPill: View {
    private let orange = Color(red: 1.0, green: 0.62, blue: 0.04)

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(orange.opacity(0.25), lineWidth: 4)
                Circle().trim(from: 0, to: 0.7)
                    .stroke(orange, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "timer")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(orange)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 0) {
                Text("Timer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Text("04:32")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(orange)
            }
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                Image(systemName: "pause.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(orange)
                    .frame(width: 36, height: 36)
                    .background(orange.opacity(0.22), in: Circle())
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.18), in: Circle())
            }
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black, in: Capsule())
        .accessibilityHidden(true)
    }
}

/// A Ukishima dock: app icons from this Mac, still pictures of the flip clock,
/// weather and music widgets (not live, so the tour always looks the same)
/// and the dock's own tiles, scaled to fit the stage.
private struct TourDockBar: View {
    var maxWidth: CGFloat = 760
    /// The toolbar step: the key row on top and no widgets, like the dock with its toolbar on.
    var showsToolbar = false
    @State private var natural = CGSize.zero
    private let icon: CGFloat = 52
    private let apps = ["/System/Library/CoreServices/Finder.app", "/Applications/Safari.app",
                        "/System/Applications/Mail.app", "/System/Applications/Calendar.app"]
    /// The dock's own tiles: launcher, downloads, trash, back to the system dock.
    private let tiles = ["square.grid.3x3.fill", "arrow.down.circle", "trash", "dock.arrow.down.rectangle"]

    private var scale: CGFloat {
        natural.width > maxWidth ? maxWidth / natural.width : 1
    }

    var body: some View {
        bar
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
            .scaleEffect(scale)
            .frame(width: natural.width * scale, height: natural.height * scale)
            .accessibilityHidden(true)
    }

    private var bar: some View {
        VStack(spacing: 14) {
            if showsToolbar { toolRow }
            row
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background(Color(white: 0.42).opacity(0.9), in: RoundedRectangle(cornerRadius: icon * 0.25 + 12, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .environment(\.colorScheme, .dark)
        .environment(\.dockIcon, icon)
    }

    /// The same keys as the dock's toolbar: your own choice, or the usual ones.
    private var toolRow: some View {
        let chosen = UkishimaDockSettings.shared.toolbarTools
        let tools = chosen.isEmpty ? UkishimaDockTool.defaults : chosen
        let height = max(24, (icon * 0.42).rounded())
        return HStack(spacing: 6) {
            ForEach(tools) { tool in
                Image(systemName: tool.symbol)
                    .font(.system(size: height * 0.46, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: height * 1.5, height: height)
                    .background(RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                        .fill(Color.white.opacity(0.12)))
            }
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            ForEach(Array(apps.enumerated()), id: \.offset) { item in
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.element))
                    .resizable()
                    .frame(width: icon, height: icon)
                    .overlay(alignment: .bottom) {
                        if item.offset < 2 { Circle().fill(Color.white.opacity(0.85)).frame(width: 4, height: 4).offset(y: 9) }
                    }
            }
            divider
            if !showsToolbar {
                flipClock
                divider
                weather
                divider
                music
                divider
            }
            ForEach(tiles, id: \.self) { symbol in
                Image(systemName: symbol)
                    .font(.system(size: icon * 0.4, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: icon, height: icon)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous))
            }
        }
    }

    private var divider: some View {
        Capsule().fill(Color.white.opacity(0.3)).frame(width: 2, height: icon * 0.7)
    }

    private var tileShape: RoundedRectangle { RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous) }

    private var flipClock: some View {
        HStack(spacing: 4) {
            ForEach(["09", "41"], id: \.self) { digits in
                Text(digits)
                    .font(.system(size: icon * 0.56, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(width: icon * 0.95, height: icon)
                    .background(Color.black, in: tileShape)
            }
        }
    }

    private var weather: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Berlin").font(.system(size: icon * 0.2, weight: .semibold))
                Text("3°").font(.system(size: icon * 0.46, weight: .bold, design: .rounded))
            }
            Image(systemName: "cloud.snow.fill").font(.system(size: icon * 0.34)).symbolRenderingMode(.multicolor)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, icon * 0.2)
        .frame(height: icon)
        .background(Color.black, in: tileShape)
    }

    private var music: some View {
        HStack(spacing: icon * 0.2) {
            Circle()
                .fill(Color(white: 0.08))
                .overlay(Circle().fill(LinearGradient(colors: [Color(red: 0.35, green: 0.45, blue: 0.62), Color(red: 0.7, green: 0.78, blue: 0.9)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                    .padding(icon * 0.22))
                .frame(width: icon * 0.82, height: icon * 0.82)
            VStack(alignment: .leading, spacing: 2) {
                Text("Feel It").font(.system(size: icon * 0.24, weight: .semibold))
                Text("Amelie Lens").font(.system(size: icon * 0.19)).foregroundStyle(.white.opacity(0.7))
                Capsule().fill(Color.white.opacity(0.25)).frame(width: icon * 2.6, height: 3)
                    .overlay(alignment: .leading) { Capsule().fill(Color.white).frame(width: icon * 0.5, height: 3) }
                    .padding(.top, 3)
            }
            HStack(spacing: icon * 0.12) {
                Image(systemName: "pause.fill")
                    .font(.system(size: icon * 0.2, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: icon * 0.42, height: icon * 0.42)
                    .background(Color.white, in: Circle())
                Image(systemName: "forward.fill")
                    .font(.system(size: icon * 0.18, weight: .bold))
                    .frame(width: icon * 0.36, height: icon * 0.36)
                    .background(Color.white.opacity(0.2), in: Circle())
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, icon * 0.16)
        .frame(height: icon)
        .background(Color(red: 0.25, green: 0.29, blue: 0.36), in: tileShape)
    }
}

/// Three real widgets and the colors they can take.
private struct TourWidgets: View {
    private let ids = ["clock.segment", "analogclock.modern", "clock.matrix"]
    private let swatches: [Color] = [IchibaStyle.accent, Color(red: 0.98, green: 0.78, blue: 0.25),
                                     Color(red: 0.35, green: 0.78, blue: 0.55), Color(red: 0.30, green: 0.55, blue: 0.95),
                                     Color(red: 0.72, green: 0.45, blue: 0.95), Color(white: 0.15)]

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                ForEach(ids, id: \.self) { id in
                    UkishimaWidgetStage(id: id, icon: 52, height: 84)
                        .frame(width: 160)
                }
            }
            HStack(spacing: 8) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { item in
                    Circle().fill(item.element).frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color.black.opacity(item.offset == 0 ? 0.7 : 0), lineWidth: 1.5).padding(-3))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white, in: Capsule())
            .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
        }
        .accessibilityHidden(true)
    }
}

private struct TourTools: View {
    private var tools: [(String, String)] {
        [("camera.viewfinder", tourText("Bildschirmfoto", "Screenshot")), ("record.circle", tourText("Aufnahme", "Recording")),
         ("doc.on.clipboard", tourText("Zwischenablage", "Clipboard")), ("rectangle.split.2x1", tourText("Fenster", "Windows")),
         ("command", tourText("Befehlsleiste", "Command bar")), ("eyedropper", tourText("Farbpipette", "Color picker")),
         ("text.viewfinder", tourText("Text erkennen", "Copy text")), ("circle.grid.cross", tourText("Radialmenü", "Radial menu"))]
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(100), spacing: 10), count: 4), spacing: 10) {
            ForEach(Array(tools.enumerated()), id: \.offset) { item in
                VStack(spacing: 6) {
                    Image(systemName: item.element.0).font(.system(size: 18, weight: .medium))
                    Text(item.element.1).font(.system(size: 10, weight: .medium)).lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(width: 100, height: 70)
                .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .frame(width: 430)
        .accessibilityHidden(true)
    }
}

/// The permissions that matter most, live: each row shows its state and opens System Settings.
private struct TourPermissions: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PermissionRow(kind: .accessibility)
            Divider()
            PermissionRow(kind: .screenRecording)
            Divider()
            HStack {
                Text(tourText("Kalender, Mikrofon und weitere", "Calendar, microphone and more"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(tourText("Alle Berechtigungen", "All permissions")) {
                    SettingsRouter.shared.page = .features
                    appDelegate()?.openSettingsWindow()
                }
                .buttonStyle(IchibaPillStyle(kind: .neutral, width: nil))
            }
        }
        .padding(22)
        .frame(width: 560)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        .padding(.top, 20)
    }
}
