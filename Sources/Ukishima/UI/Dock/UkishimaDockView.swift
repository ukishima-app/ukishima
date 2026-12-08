// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One app in the dock: pinned, running, or both.
struct UkishimaDockApp: Identifiable, Equatable {
    let bundleID: String
    let url: URL
    let name: String
    var running: NSRunningApplication?
    var id: String { bundleID }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bundleID == rhs.bundleID && lhs.running?.processIdentifier == rhs.running?.processIdentifier
    }
}

/// Pinned apps and the apps that are running, kept up to date.
@MainActor
final class UkishimaDockApps: ObservableObject {
    static let shared = UkishimaDockApps()

    @Published private(set) var pinned: [UkishimaDockApp] = []
    @Published private(set) var others: [UkishimaDockApp] = []
    private var observers: [NSObjectProtocol] = []
    private var settingsWatch: Any?

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { UkishimaDockApps.shared.reload() }
            })
        }
        settingsWatch = UkishimaDockSettings.shared.$pinned.sink { _ in
            DispatchQueue.main.async { UkishimaDockApps.shared.reload() }
        }
        reload()
    }

    func reload() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        func runningApp(_ id: String) -> NSRunningApplication? { running.first { $0.bundleIdentifier == id } }
        let pinnedIDs = UkishimaDockSettings.shared.pinned
        pinned = pinnedIDs.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return UkishimaDockApp(bundleID: id, url: url, name: Self.name(of: url), running: runningApp(id))
        }
        others = running.compactMap { app in
            guard let id = app.bundleIdentifier, !pinnedIDs.contains(id), id != Bundle.main.bundleIdentifier,
                  let url = app.bundleURL else { return nil }
            return UkishimaDockApp(bundleID: id, url: url, name: app.localizedName ?? Self.name(of: url), running: app)
        }
    }

    static func name(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func open(_ app: UkishimaDockApp) {
        if let running = app.running, !running.isTerminated {
            running.activate()
        } else {
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func open(_ files: [URL], with app: UkishimaDockApp) {
        NSWorkspace.shared.open(files, withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct UkishimaDockView: View {
    let edge: UkishimaDockEdge
    let onSize: (CGSize) -> Void
    @ObservedObject private var apps = UkishimaDockApps.shared

    private var vertical: Bool { edge.isVertical }

    var body: some View {
        stack {
            ForEach(apps.pinned) { app in UkishimaDockAppButton(app: app, edge: edge) }
            divider
            UkishimaDockClock(vertical: vertical).dockSlot(edge: edge)
            UkishimaDockAgenda(vertical: vertical).dockSlot(edge: edge)
            UkishimaDockMusic(vertical: vertical).dockSlot(edge: edge)
            if NotchTimerSupport.isEnabled() {
                UkishimaDockTimer(vertical: vertical).dockSlot(edge: edge)
            }
            divider
            if !apps.others.isEmpty { UkishimaDockRunningFolder(apps: apps.others).dockSlot(edge: edge) }
            UkishimaDockDownloads().dockSlot(edge: edge)
            UkishimaDockTrash().dockSlot(edge: edge)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize($0) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ukishima-Dock")
    }

    @ViewBuilder private func stack<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if vertical {
            VStack(spacing: 8) { content() }
        } else {
            HStack(alignment: .bottom, spacing: 8) { content() }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.22))
            .frame(width: vertical ? 40 : 1, height: vertical ? 1 : 44)
            .padding(vertical ? .vertical : .bottom, vertical ? 0 : 8)
            .accessibilityHidden(true)
    }
}

// MARK: - Slots

private struct DockSlot: ViewModifier {
    let edge: UkishimaDockEdge
    var running = false

    @ViewBuilder func body(content: Content) -> some View {
        let dot = Circle().fill(Color.white.opacity(running ? 0.85 : 0)).frame(width: 4, height: 4)
            .accessibilityHidden(true)
        switch edge {
        case .bottom: VStack(spacing: 4) { content; dot }
        case .left: HStack(spacing: 4) { dot; content }
        case .right: HStack(spacing: 4) { content; dot }
        }
    }
}

extension View {
    fileprivate func dockSlot(edge: UkishimaDockEdge, running: Bool = false) -> some View {
        modifier(DockSlot(edge: edge, running: running))
    }
}

private enum DockMetrics {
    static let icon: CGFloat = 52
    static let radius: CGFloat = 13
    static let tile = Color.white.opacity(0.08)
    static let secondary = Color.white.opacity(0.7)
    static let accentOnBlack = Color(red: 0.91, green: 0.341, blue: 0.29)
}

/// Every pressable thing in the dock gets the same short press.
private struct DockPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

// MARK: - Apps

private struct UkishimaDockAppButton: View {
    let app: UkishimaDockApp
    let edge: UkishimaDockEdge
    @State private var targeted = false

    var body: some View {
        Button { UkishimaDockApps.shared.open(app) } label: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable()
                .frame(width: DockMetrics.icon, height: DockMetrics.icon)
                .scaleEffect(targeted ? 1.08 : 1)
        }
        .buttonStyle(DockPressStyle())
        .help(app.name)
        .accessibilityLabel(app.name)
        .accessibilityValue(app.running == nil ? "" : "läuft")
        .dropDestination(for: URL.self) { urls, _ in
            UkishimaDockApps.shared.open(urls, with: app)
            return true
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button("Aus dem Dock entfernen") { UkishimaDockSettings.shared.togglePin(app.bundleID) }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            if let running = app.running {
                Divider()
                Button("Beenden") { running.terminate() }
            }
        }
        .dockSlot(edge: edge, running: app.running != nil)
    }
}

private struct UkishimaDockRunningFolder: View {
    let apps: [UkishimaDockApp]

    var body: some View {
        Menu {
            ForEach(apps) { app in
                Button(app.name) { UkishimaDockApps.shared.open(app) }
            }
            Divider()
            Menu("Im Dock behalten") {
                ForEach(apps) { app in
                    Button(app.name) { UkishimaDockSettings.shared.togglePin(app.bundleID) }
                }
            }
        } label: {
            LazyVGrid(columns: [GridItem(.fixed(18), spacing: 4), GridItem(.fixed(18), spacing: 4)], spacing: 4) {
                ForEach(apps.prefix(4)) { app in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 18, height: 18)
                }
            }
            .frame(width: DockMetrics.icon, height: DockMetrics.icon)
            .background(RoundedRectangle(cornerRadius: DockMetrics.radius, style: .continuous).fill(DockMetrics.tile))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help("Weitere laufende Apps: \(apps.count)")
        .accessibilityLabel("Weitere laufende Apps, \(apps.count)")
    }
}

private struct UkishimaDockDownloads: View {
    var body: some View {
        Button {
            if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                NSWorkspace.shared.open(url)
            }
        } label: { symbolTile("arrow.down.circle") }
        .buttonStyle(DockPressStyle())
        .help("Downloads")
        .accessibilityLabel("Downloads")
    }
}

private struct UkishimaDockTrash: View {
    @State private var targeted = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash"))
        } label: { symbolTile("trash").scaleEffect(targeted ? 1.08 : 1) }
        .buttonStyle(DockPressStyle())
        .help("Papierkorb")
        .accessibilityLabel("Papierkorb")
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls where url.isFileURL { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            return true
        } isTargeted: { targeted = $0 }
    }
}

private func symbolTile(_ symbol: String) -> some View {
    Image(systemName: symbol)
        .font(.system(size: 22, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: DockMetrics.icon, height: DockMetrics.icon)
        .background(RoundedRectangle(cornerRadius: DockMetrics.radius, style: .continuous).fill(DockMetrics.tile))
}

// MARK: - Widgets

private struct DockTile<Content: View>: View {
    let vertical: Bool
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: vertical ? DockMetrics.icon : width, height: vertical ? height : DockMetrics.icon)
            .background(RoundedRectangle(cornerRadius: DockMetrics.radius, style: .continuous).fill(DockMetrics.tile))
            .clipShape(RoundedRectangle(cornerRadius: DockMetrics.radius, style: .continuous))
    }
}

private struct UkishimaDockClock: View {
    let vertical: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let hour = context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)))
            let minute = context.date.formatted(.dateTime.minute(.twoDigits))
            DockTile(vertical: vertical, width: 120, height: 60) {
                Group {
                    if vertical {
                        VStack(spacing: 0) { Text(hour); Text(minute) }.font(.system(size: 19, weight: .semibold))
                    } else {
                        Text("\(hour):\(minute)").font(.system(size: 28, weight: .semibold))
                    }
                }
                .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hour):\(minute) Uhr")
        }
    }
}

private struct UkishimaDockAgenda: View {
    let vertical: Bool
    @ObservedObject private var calendar = NotchCalendarService.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let next = NotchCalendarSupport.isEnabled() ? calendar.events.first { $0.end > now && !$0.allDay } : nil
            DockTile(vertical: vertical, width: 210, height: 76) {
                if vertical {
                    VStack(spacing: 2) {
                        dateBlock(now)
                        if let next { Text(Self.until(next.start, now: now)).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DockMetrics.secondary) }
                    }
                } else {
                    HStack(spacing: 12) {
                        dateBlock(now).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.map { $0.title.isEmpty ? "Ohne Titel" : $0.title } ?? "Keine Termine mehr")
                                .font(.system(size: 12, weight: .semibold))
                            if let next {
                                Text(Self.until(next.start, now: now) + " · "
                                     + next.start.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(DockMetrics.secondary)
                            }
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                }
            }
            .help(next.map { "\($0.title), \($0.start.formatted(date: .omitted, time: .shortened))" } ?? "Keine Termine mehr")
            .accessibilityElement(children: .combine)
        }
    }

    private func dateBlock(_ now: Date) -> some View {
        VStack(spacing: 0) {
            Text(now.formatted(.dateTime.weekday(.abbreviated)).prefix(2).uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DockMetrics.accentOnBlack)
            Text(now.formatted(.dateTime.day())).font(.system(size: 22, weight: .semibold))
        }
    }

    private static func until(_ start: Date, now: Date) -> String {
        let minutes = Int(start.timeIntervalSince(now) / 60)
        if minutes <= 0 { return "läuft" }
        if minutes < 60 { return "in \(minutes) Min." }
        return "in \(minutes / 60) Std."
    }
}

private struct UkishimaDockMusic: View {
    let vertical: Bool
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        let playback = music.playback
        DockTile(vertical: vertical, width: 230, height: DockMetrics.icon) {
            if vertical {
                ZStack {
                    cover
                    playButton(playback, size: 28)
                }
            } else {
                HStack(spacing: 10) {
                    cover.frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playback?.track.title ?? "Gerade läuft nichts").font(.system(size: 12, weight: .semibold))
                        if let artist = playback?.track.artist {
                            Text(artist).font(.system(size: 11, weight: .medium)).foregroundStyle(DockMetrics.secondary)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    playButton(playback, size: 32)
                }
                .padding(.horizontal, 8)
            }
        }
        .help([playback?.track.title, playback?.track.artist].compactMap { $0 }.joined(separator: " · "))
    }

    @ViewBuilder private var cover: some View {
        if let artwork = music.artwork {
            Image(nsImage: artwork).resizable().scaledToFill()
        } else {
            ZStack {
                Color(red: 0.478, green: 0.137, blue: 0.094)
                Image(systemName: "music.note").font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private func playButton(_ playback: NotchPlayback?, size: CGFloat) -> some View {
        Button { music.send(.toggle) } label: {
            Image(systemName: playback?.isPlaying == true ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: size, height: size)
                .background(Circle().fill(.white))
        }
        .buttonStyle(DockPressStyle())
        .disabled(playback == nil)
        .opacity(playback == nil ? 0.4 : 1)
        .help(playback?.isPlaying == true ? "Pause" : "Abspielen")
        .accessibilityLabel(playback?.isPlaying == true ? "Pause" : "Abspielen")
    }
}

private struct UkishimaDockTimer: View {
    let vertical: Bool
    @ObservedObject private var timer = NotchTimerService.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let session = timer.session
            let reading = session.reading(at: timer.now)
            let minutes = Int(reading) / 60
            let seconds = Int(reading) % 60
            let text = session.hasSession ? String(format: "%d:%02d", minutes, seconds) : "25:00"
            DockTile(vertical: vertical, width: 150, height: DockMetrics.icon) {
                if vertical {
                    Button(action: action) {
                        Text(session.hasSession ? "\(max(1, Int(ceil(reading / 60))))" : "25")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(session.isRunning ? DockMetrics.accentOnBlack : .white)
                            .frame(width: 40, height: 40)
                            .background(Circle().strokeBorder(session.isRunning ? DockMetrics.accentOnBlack : .white.opacity(0.3),
                                                              lineWidth: 3))
                    }
                    .buttonStyle(DockPressStyle())
                } else {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.hasSession ? "Fokus" : "Fokus starten")
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(DockMetrics.secondary)
                            Text(text).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(session.isRunning ? DockMetrics.accentOnBlack : .white)
                        }
                        Spacer(minLength: 4)
                        Button(action: action) {
                            Image(systemName: session.isRunning ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(DockPressStyle())
                    }
                    .padding(.leading, 14).padding(.trailing, 8)
                }
            }
            .help(session.hasSession ? "Fokus: \(text)" : "Fokus-Timer mit 25 Minuten starten")
            .accessibilityElement(children: .combine)
            .accessibilityLabel(session.hasSession ? "Fokus-Timer, \(text)" : "Fokus-Timer starten")
        }
    }

    private func action() {
        if timer.session.completed { timer.cancel() }
        if timer.session.hasSession { timer.pauseOrResume() } else { timer.start(mode: .pomodoro, minutes: 25) }
    }
}
