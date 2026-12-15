// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

// MARK: - Shared

/// Title, artist and the progress of what is playing, for every music widget.
private struct DockTrackText: View {
    let playback: NotchPlayback?
    let icon: CGFloat
    var showsProgress = true
    var showsTimes = true
    /// The playing app's icon before the title; a click brings that app and its tab to the front.
    var showsSource = false

    var body: some View {
        let titleSize = max(12, icon * 0.2)
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: titleSize * 0.35) {
                if showsSource, playback != nil { DockSourceButton(size: titleSize * 1.3) }
                Text(playback?.track.title ?? "Gerade läuft nichts")
                    .font(.system(size: titleSize, weight: .semibold))
            }
            if let artist = playback?.track.artist, DockDensity(icon) >= .regular {
                Text(artist)
                    .font(.system(size: max(11, icon * 0.17), weight: .medium))
                    .foregroundStyle(DockMetrics.secondary)
            }
            if showsProgress, let playback, playback.duration > 0, DockDensity(icon) >= .regular {
                DockTrackProgress(playback: playback, icon: icon, showsTimes: showsTimes && DockDensity(icon) >= .roomy)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A thin bar, and the times under it once there is room.
private struct DockTrackProgress: View {
    let playback: NotchPlayback
    let icon: CGFloat
    var showsTimes = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = playback.position(at: context.date)
            let fraction = playback.duration > 0 ? elapsed / playback.duration : 0
            VStack(spacing: 2) {
                GeometryReader { proxy in
                    Capsule().fill(DockMetrics.ink.opacity(0.25))
                        .overlay(alignment: .leading) { Capsule().fill(DockMetrics.ink).frame(width: proxy.size.width * fraction) }
                }
                .frame(height: 3)
                if showsTimes {
                    HStack {
                        Text(clock(elapsed))
                        Spacer()
                        Text(clock(playback.duration))
                    }
                    .font(.system(size: max(10, icon * 0.14), weight: .medium).monospacedDigit())
                    .foregroundStyle(DockMetrics.secondary)
                }
            }
            .padding(.top, 3)
            .accessibilityHidden(true)
        }
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Play or pause on an ink disc, and the skip buttons beside it.
private struct DockTransport: View {
    let size: CGFloat
    var showsPrevious = false
    var showsNext = true
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        let playing = music.playback?.isPlaying == true
        HStack(spacing: size * 0.18) {
            if showsPrevious { skip("backward.fill", .previous, label: "Zurück") }
            Button { music.send(.toggle) } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(DockMetrics.paper)
                    .frame(width: size, height: size)
                    .background(Circle().fill(DockMetrics.ink))
            }
            .buttonStyle(DockPressStyle())
            .disabled(music.playback == nil)
            .opacity(music.playback == nil ? 0.4 : 1)
            .dockTooltip(playing ? "Pause" : "Abspielen")
            .accessibilityLabel(playing ? "Pause" : "Abspielen")
            if showsNext { skip("forward.fill", .next, label: "Weiter") }
        }
    }

    private func skip(_ symbol: String, _ command: NotchPlaybackCommand, label: String) -> some View {
        Button { music.send(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(DockMetrics.ink)
                .frame(width: size * 0.86, height: size * 0.86)
                .background(Circle().fill(DockMetrics.ink.opacity(0.16)))
        }
        .buttonStyle(DockPressStyle())
        .disabled(!music.canPerform(command))
        .dockTooltip(label)
        .accessibilityLabel(label)
    }
}

/// The app the music plays in, as a round button with its icon. A click
/// brings that app to the front, or opens it again if it was closed.
private struct DockSourceButton: View {
    let size: CGFloat
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        let track = music.playback?.track
        let app = track.flatMap {
            RadialNowPlayingApplication.playerApplication(bundleIdentifier: $0.appBundleIdentifier, pid: $0.appPID)
        }
        let name = app?.localizedName ?? "Quelle"
        Button { open(app, bundle: app?.bundleIdentifier ?? track?.appBundleIdentifier, title: track?.title) } label: {
            Group {
                if let icon = app?.icon {
                    Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                } else {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: size * 0.7, weight: .semibold))
                        .foregroundStyle(DockMetrics.secondary)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(DockPressStyle())
        .disabled(track == nil)
        .opacity(track == nil ? 0.4 : 1)
        .dockTooltip("\(name) öffnen")
        .accessibilityLabel("\(name) öffnen")
    }

    /// In a browser the tab that plays comes to the front too, found by the
    /// track's title in its tab title; otherwise, or when no tab matches, the app.
    private func open(_ app: NSRunningApplication?, bundle: String?, title: String?) {
        let bringApp: () -> Void = {
            if let app, !app.isTerminated {
                _ = app.unhide()
                _ = app.activate()
            } else if let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
        guard let bundle, let title, !title.isEmpty, app?.isTerminated == false,
              let script = Self.tabScript(bundle: bundle, title: title) else { return bringApp() }
        // Off the main thread: a browser that is slow to answer must not hold up the dock.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppleScriptRunner.run(script)
            if !(result.ok && result.output == "ok") { DispatchQueue.main.async { bringApp() } }
        }
    }

    private static let chromium: Set<String> = ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev",
                                                "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
                                                "org.chromium.Chromium"]

    /// Selects the first tab whose title holds the track's title, raises its window and the browser.
    private static func tabScript(bundle: String, title: String) -> String? {
        let query = AppleScriptRunner.literal(String(title.prefix(80)))
        let target = AppleScriptRunner.literal(bundle)
        if chromium.contains(bundle) {
            return """
            tell application id \(target)
                repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        if (title of t) contains \(query) then
                            set active tab index of w to i
                            try
                                if minimized of w then set minimized of w to false
                            end try
                            set index of w to 1
                            activate
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            return "none"
            """
        }
        if bundle == "com.apple.Safari" {
            return """
            tell application id \(target)
                repeat with w in windows
                    repeat with t in tabs of w
                        if (name of t) contains \(query) then
                            set current tab of w to t
                            try
                                if miniaturized of w then set miniaturized of w to false
                            end try
                            set index of w to 1
                            activate
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            return "none"
            """
        }
        return nil
    }
}

/// The tile's colour taken from the cover, when the widget's style asks for it.
private struct DockCoverFill {
    @MainActor
    static func color(_ look: DockWidgetLook, artwork: NSImage?) -> Color? {
        look.style.coverTint ?? false ? UkishimaCoverTint.color(for: artwork) : nil
    }
}

/// The cover, or a note while there is none.
private struct DockCover: View {
    let icon: CGFloat
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        if let artwork = music.artwork {
            Image(nsImage: artwork).resizable().scaledToFill()
        } else {
            ZStack {
                DockMetrics.ink.opacity(0.12)
                Image(systemName: "music.note").font(.system(size: icon * 0.26, weight: .medium))
                    .foregroundStyle(DockMetrics.ink.opacity(0.7))
            }
        }
    }
}

// MARK: - Plattenspieler

/// A record turning on its platter with the cover as its label. Playing, the
/// tone arm swings onto the record; paused, it swings back to its rest and
/// the record slows to a stop.
private struct DockTurntable: View {
    let size: CGFloat
    /// Cropped: a big platter cut off by the tile's left edge, without the
    /// tone arm. Nil draws the whole turntable.
    var cropped: CGSize? = nil
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let playing = music.playback?.isPlaying == true
        let record = size
        Group {
            if let cropped { croppedBody(cropped, playing: playing) } else { wholeBody(record, playing: playing) }
        }
        .accessibilityHidden(true)
    }

    /// The record is drawn once and turned by Core Animation, so the turning
    /// never waits for the dock's other work on the main thread.
    private func spinning(_ side: CGFloat, playing: Bool) -> some View {
        DockSpinningRecord(side: side, center: CGPoint(x: side / 2, y: side / 2), corner: 0,
                           artwork: music.artwork, playing: playing && !reduceMotion)
            .frame(width: side, height: side)
    }

    /// The record's right part shows: its centre lies near the tile's left
    /// edge, so it turns in from the side. No tone arm here.
    private func croppedBody(_ area: CGSize, playing: Bool) -> some View {
        // Cut off inside the view itself: SwiftUI's clipping does not reach a
        // platform view, so it also rounds the tile's left corners on its own.
        return DockSpinningRecord(side: area.height * 1.55, center: CGPoint(x: area.width * 0.02, y: area.height / 2),
                                  corner: area.height * 0.25, artwork: music.artwork, playing: playing && !reduceMotion)
            .frame(width: area.width, height: area.height)
    }

    private func wholeBody(_ record: CGFloat, playing: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            spinning(record, playing: playing)
            arm(record, length: record * 0.62)
                .rotationEffect(.degrees(playing ? 26 : 0), anchor: .top)
                .offset(x: record * 0.98, y: record * 0.02)
                .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.12), value: playing)
        }
        .frame(width: record * 1.16, height: record, alignment: .leading)
    }

    private func arm(_ side: CGFloat, length: CGFloat) -> some View {
        VStack(spacing: 0) {
            Circle().fill(Color(white: 0.55))
                .overlay(Circle().fill(Color(white: 0.3)).padding(side * 0.03))
                .frame(width: side * 0.14, height: side * 0.14)
                .offset(y: -side * 0.07)
                .padding(.bottom, -side * 0.07)
            Capsule().fill(Color(white: 0.78)).frame(width: max(1.5, side * 0.035), height: length)
            RoundedRectangle(cornerRadius: side * 0.02).fill(Color(white: 0.7))
                .frame(width: side * 0.08, height: side * 0.12)
        }
        .frame(width: side * 0.14)
        .offset(x: -side * 0.07)
        .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
    }
}

/// The record turned by Core Animation, the way the website turns it with CSS:
/// the turning runs in the window server, so a busy main thread cannot make it
/// stutter. Stopping keeps the record where it stands; starting turns on from there.
private struct DockSpinningRecord: NSViewRepresentable {
    /// The record's size, and its centre within the view, from the top left.
    let side: CGFloat
    let center: CGPoint
    /// Rounds the view's left corners, where it meets the tile's edge.
    let corner: CGFloat
    let artwork: NSImage?
    let playing: Bool

    func makeNSView(context: Context) -> SpinView { SpinView() }

    func updateNSView(_ view: SpinView, context: Context) {
        view.place(side: side, center: center, corner: corner)
        view.update(side: side, artwork: artwork, playing: playing)
    }

    final class SpinView: NSView {
        private let disc = CALayer()
        private var discSide: CGFloat = 0
        private var discCenter: CGPoint = .zero
        private var drawnSide: CGFloat = 0
        private weak var drawnArtwork: NSImage?
        private var drawnEmpty = false
        private var spinning = false
        /// 33⅓ turns a minute.
        private static let turn: CFTimeInterval = 1.8

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.cornerCurve = .continuous
            layer?.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            disc.contentsGravity = .resizeAspect
            layer?.addSublayer(disc)
        }

        required init?(coder: NSCoder) { nil }

        /// Clicks go to the widget around it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        @MainActor
        func place(side: CGFloat, center: CGPoint, corner: CGFloat) {
            layer?.cornerRadius = corner
            guard side != discSide || center != discCenter else { return }
            discSide = side
            discCenter = center
            needsLayout = true
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            disc.bounds = CGRect(x: 0, y: 0, width: discSide, height: discSide)
            // The layer counts from the bottom up; the centre came from the top down.
            disc.position = CGPoint(x: discCenter.x, y: bounds.height - discCenter.y)
            CATransaction.commit()
        }

        @MainActor
        func update(side: CGFloat, artwork: NSImage?, playing: Bool) {
            if side != drawnSide || artwork !== drawnArtwork || (artwork == nil) != drawnEmpty {
                drawnSide = side
                drawnArtwork = artwork
                drawnEmpty = artwork == nil
                let renderer = ImageRenderer(content: DockRecordDisc(side: side, artwork: artwork))
                renderer.scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                disc.contents = renderer.cgImage
                CATransaction.commit()
            }
            guard playing != spinning else { return }
            spinning = playing
            // Where the record stands now, also halfway through a turn.
            let now = (disc.presentation() ?? disc).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            disc.removeAnimation(forKey: "spin")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            disc.setValue(now, forKeyPath: "transform.rotation.z")
            CATransaction.commit()
            guard playing else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = now
            spin.toValue = now - 2 * Double.pi // clockwise
            spin.duration = Self.turn
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            disc.add(spin, forKey: "spin")
        }
    }
}

/// The record: platter, grooves, a sheen and the cover as its label. Drawn
/// once into a single layer; it only changes with the cover.
private struct DockRecordDisc: View, Equatable {
    let side: CGFloat
    let artwork: NSImage?

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.side == rhs.side && lhs.artwork === rhs.artwork }

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.06))
            // Grooves: a few faint rings catch the light.
            ForEach([0.92, 0.8, 0.68, 0.56], id: \.self) { scale in
                Circle().stroke(Color.white.opacity(0.07), lineWidth: max(0.5, side * 0.006))
                    .frame(width: side * scale, height: side * scale)
            }
            // A sheen that turns with the record shows it spinning.
            Circle().fill(AngularGradient(colors: [.white.opacity(0), .white.opacity(0.1), .white.opacity(0),
                                                   .white.opacity(0.1), .white.opacity(0)], center: .center))
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().scaledToFill()
                } else {
                    Color(white: 0.25)
                }
            }
            .frame(width: side * 0.42, height: side * 0.42)
            .clipShape(Circle())
            Circle().fill(Color(white: 0.85)).frame(width: side * 0.05, height: side * 0.05)
        }
        .frame(width: side, height: side)
    }
}

/// The turntable beside the track and its buttons; narrow, the turntable alone.
struct UkishimaDockVinyl: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.dockWidgetLook) private var look
    private var coverFill: Color? { DockCoverFill.color(look, artwork: music.artwork) }
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let record = icon - DockMetrics.inset(icon)
        DockTile(vertical: vertical, width: DockWidgetWidths.value("music.vinyl", width, icon: icon),
                 fill: coverFill) {
            if vertical || width == .narrow {
                DockTurntable(size: record * (vertical ? 0.8 : 1))
                    .contentShape(Rectangle())
                    .onTapGesture { music.send(.toggle) }
                    .help("Abspielen oder anhalten")
            } else {
                HStack(spacing: DockMetrics.inset(icon)) {
                    DockTurntable(size: record, cropped: CGSize(width: icon * 1.05, height: icon))
                    DockTrackText(playback: music.playback, icon: icon, showsSource: true)
                    DockTransport(size: icon * 0.36, showsPrevious: width == .wide)
                }
                .padding(.trailing, DockMetrics.inset(icon))
            }
        }
        .help([music.playback?.track.title, music.playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }
}

// MARK: - Albumcover

/// The cover across the whole tile with a thin progress line; pointing at it shows play and pause.
struct UkishimaDockCoverOnly: View {
    let vertical: Bool
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.dockIcon) private var icon
    @State private var hovering = false

    var body: some View {
        DockTile(vertical: vertical, width: DockWidgetWidths.value("music.cover", .normal, icon: icon)) {
            ZStack(alignment: .bottom) {
                DockCover(icon: icon)
                if let playback = music.playback, playback.duration > 0 {
                    DockTrackProgress(playback: playback, icon: icon, showsTimes: false)
                        .padding(.horizontal, icon * 0.12)
                        .padding(.bottom, icon * 0.1)
                        .environment(\.colorScheme, .dark)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                }
                if hovering {
                    DockTransport(size: icon * 0.42, showsNext: false)
                        .environment(\.colorScheme, .dark)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black.opacity(0.35))
                        .transition(.opacity)
                }
            }
        }
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hovering = inside } }
        .help([music.playback?.track.title, music.playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }
}

// MARK: - Cover-Player

/// The cover on the left, fading into its own colour, with the track and the buttons.
struct UkishimaDockCoverPlayer: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let tint = UkishimaCoverTint.color(for: music.artwork) ?? DockMetrics.tile
        DockTile(vertical: vertical, width: DockWidgetWidths.value("music.coverplayer", width, icon: icon), fill: tint) {
            if vertical {
                DockCover(icon: icon)
            } else {
                HStack(spacing: DockMetrics.inset(icon)) {
                    DockCover(icon: icon)
                        .frame(width: icon * 1.1, height: icon)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                    DockTrackText(playback: music.playback, icon: icon)
                    if width != .narrow {
                        DockTransport(size: icon * 0.36, showsPrevious: width == .wide)
                            .padding(.trailing, DockMetrics.inset(icon))
                    }
                }
                .padding(.trailing, width == .narrow ? DockMetrics.inset(icon) : 0)
            }
        }
        .help([music.playback?.track.title, music.playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }
}

// MARK: - Kompakt

/// Cover, track and progress; pointing at it swaps the progress for the buttons.
struct UkishimaDockCompactPlayer: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.dockWidgetLook) private var look
    private var coverFill: Color? { DockCoverFill.color(look, artwork: music.artwork) }
    @Environment(\.dockIcon) private var icon
    @State private var hovering = false

    var body: some View {
        DockTile(vertical: vertical, width: DockWidgetWidths.value("music.compact", width, icon: icon),
                 fill: coverFill) {
            if vertical {
                DockCover(icon: icon)
                    .frame(width: icon - 2 * DockMetrics.inset(icon), height: icon - 2 * DockMetrics.inset(icon))
                    .clipShape(RoundedRectangle(cornerRadius: icon * 0.14, style: .continuous))
            } else {
                HStack(spacing: DockMetrics.inset(icon)) {
                    DockCover(icon: icon)
                        .frame(width: icon - 2 * DockMetrics.inset(icon), height: icon - 2 * DockMetrics.inset(icon))
                        .clipShape(RoundedRectangle(cornerRadius: icon * 0.14, style: .continuous))
                    DockTrackText(playback: music.playback, icon: icon, showsProgress: !hovering)
                    if hovering {
                        DockTransport(size: icon * 0.36, showsPrevious: width != .narrow)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .padding(.horizontal, DockMetrics.inset(icon))
            }
        }
        .onHover { inside in withAnimation(.easeOut(duration: 0.16)) { hovering = inside } }
        .help([music.playback?.track.title, music.playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }
}

// MARK: - Kassette

/// A cassette with the track on its label. Playing, both reels turn; the tape
/// runs from the left reel to the right one as the track goes on.
private struct DockCassette: View {
    let height: CGFloat
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dockWidgetLook) private var look

    var body: some View {
        let playing = music.playback?.isPlaying == true
        let width = height * 1.58
        ZStack {
            // The shell, with a label strip in the accent.
            RoundedRectangle(cornerRadius: height * 0.1, style: .continuous).fill(Color(white: 0.16))
            RoundedRectangle(cornerRadius: height * 0.06, style: .continuous)
                .fill(look.accent)
                .frame(width: width * 0.86, height: height * 0.22)
                .overlay {
                    Text(music.playback?.track.title ?? "Leer")
                        .font(.system(size: max(8, height * 0.13), weight: .semibold))
                        .foregroundStyle(look.onAccent)
                        .lineLimit(1)
                        .padding(.horizontal, height * 0.08)
                }
                .offset(y: -height * 0.3)
            // The window with both reels.
            RoundedRectangle(cornerRadius: height * 0.08, style: .continuous)
                .fill(Color(white: 0.06))
                .frame(width: width * 0.62, height: height * 0.36)
                .offset(y: height * 0.08)
            // Only the reels move, so each frame redraws as little as possible.
            TimelineView(.animation(paused: !playing || reduceMotion)) { context in
                let progress = music.playback.map { $0.duration > 0 ? $0.position(at: context.date) / $0.duration : 0 } ?? 0
                let turn = playing && !reduceMotion
                    ? (context.date.timeIntervalSinceReferenceDate * 140).truncatingRemainder(dividingBy: 360) : 0
                HStack(spacing: width * 0.16) {
                    reel(tape: 1 - progress, turn: turn)
                    reel(tape: progress, turn: turn)
                }
                .transaction { $0.animation = nil }
            }
            .offset(y: height * 0.08)
            // The opening at the bottom where the head meets the tape.
            Trapezoid().fill(Color(white: 0.1))
                .frame(width: width * 0.5, height: height * 0.16)
                .offset(y: height * 0.42)
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    /// A hub with spokes, wound with as much tape as it holds now.
    private func reel(tape: Double, turn: Double) -> some View {
        let hub = height * 0.16
        let full = height * 0.34
        return ZStack {
            Circle().fill(Color(red: 0.24, green: 0.16, blue: 0.11))
                .frame(width: hub + (full - hub) * tape, height: hub + (full - hub) * tape)
            Circle().fill(Color(white: 0.85)).frame(width: hub, height: hub)
            ForEach(0..<3, id: \.self) { spoke in
                Capsule().fill(Color(white: 0.4))
                    .frame(width: hub * 0.14, height: hub * 0.42)
                    .offset(y: -hub * 0.2)
                    .rotationEffect(.degrees(Double(spoke) * 120 + turn))
            }
        }
        .frame(width: full, height: full)
    }
}

private struct Trapezoid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.12, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The cassette beside the track and its buttons; narrow, the cassette alone.
struct UkishimaDockTape: View {
    let vertical: Bool
    let width: UkishimaDockWidth
    @ObservedObject private var music = NotchMusicService.shared
    @Environment(\.dockWidgetLook) private var look
    private var coverFill: Color? { DockCoverFill.color(look, artwork: music.artwork) }
    @Environment(\.dockIcon) private var icon

    var body: some View {
        let height = icon - 2 * DockMetrics.inset(icon) * 0.6
        DockTile(vertical: vertical, width: DockWidgetWidths.value("music.tape", width, icon: icon),
                 fill: coverFill) {
            if vertical || width == .narrow {
                DockCassette(height: vertical ? height * 0.6 : height)
                    .contentShape(Rectangle())
                    .onTapGesture { music.send(.toggle) }
                    .help("Abspielen oder anhalten")
            } else {
                HStack(spacing: DockMetrics.inset(icon)) {
                    DockCassette(height: height)
                    DockTrackText(playback: music.playback, icon: icon)
                    DockTransport(size: icon * 0.36, showsPrevious: width == .wide)
                }
                .padding(.horizontal, DockMetrics.inset(icon) * 0.6)
            }
        }
        .help([music.playback?.track.title, music.playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }
}
