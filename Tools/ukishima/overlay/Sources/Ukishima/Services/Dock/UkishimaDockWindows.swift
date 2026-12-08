// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Combine

/// The windows the dock shows: minimized windows as their own tiles, and
/// every window of an app when the pointer rests on it. Built on the window
/// list, the activation and the thumbnails the switcher already uses.
@MainActor
final class UkishimaDockWindows: ObservableObject {
    static let shared = UkishimaDockWindows()

    @Published private(set) var minimized: [SwitcherItem] = []
    @Published private(set) var thumbnails: [CGWindowID: CGImage] = [:]

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var minimizedCapture: Task<Void, Never>?
    private var previewCapture: Task<Void, Never>?

    private static let interval: TimeInterval = 3

    /// Starts watching while the dock shows; stops when it is turned off.
    func setRunning(_ running: Bool) {
        guard running != (timer != nil) else { return }
        if running {
            let timer = Timer(timeInterval: Self.interval, repeats: true) { _ in
                MainActor.assumeIsolated { UkishimaDockWindows.shared.refresh() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification,
                         NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                         NSWorkspace.didUnhideApplicationNotification] {
                observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { UkishimaDockWindows.shared.refreshSoon() }
                })
            }
            refresh()
        } else {
            timer?.invalidate()
            timer = nil
            observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
            observers = []
            minimizedCapture?.cancel()
            minimized = []
        }
    }

    /// Windows of one app, in the order the switcher would show them.
    func windows(of pid: pid_t) -> [SwitcherItem] {
        guard Permissions.shared.accessibility else { return [] }
        return WindowEnumerator.listWindows(for: pid, maximumCount: 12)
    }

    func refresh() {
        guard Permissions.shared.accessibility else {
            if !minimized.isEmpty { minimized = [] }
            return
        }
        let snapshot = WindowEnumerator.snapshot()
        let own = ProcessInfo.processInfo.processIdentifier
        let pids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != own }
            .map(\.processIdentifier)
        let found = pids.flatMap {
            WindowEnumerator.listWindows(for: $0, maximumCount: 12, snapshot: snapshot).filter(\.isMinimized)
        }
        if found.map(\.id) != minimized.map(\.id) {
            minimized = found
            minimizedCapture?.cancel()
            minimizedCapture = capture(found)
        }
        let keep = Set(found.compactMap(\.windowID))
        if thumbnails.keys.contains(where: { !keep.contains($0) }) {
            thumbnails = thumbnails.filter { keep.contains($0.key) || previewIDs.contains($0.key) }
        }
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { UkishimaDockWindows.shared.refresh() }
    }

    /// Windows the hover preview shows right now; their thumbnails stay.
    private var previewIDs: Set<CGWindowID> = []

    /// Thumbnails for the hover preview.
    func capturePreviews(for items: [SwitcherItem]) {
        previewIDs = Set(items.compactMap(\.windowID))
        for id in previewIDs where thumbnails[id] == nil {
            if let cached = WindowPreviewProvider.shared.cachedPreview(for: id) { thumbnails[id] = cached }
        }
        previewCapture?.cancel()
        previewCapture = capture(items)
    }

    func endPreviews() {
        previewCapture?.cancel()
        previewIDs = []
    }

    private func capture(_ items: [SwitcherItem]) -> Task<Void, Never>? {
        for id in items.compactMap(\.windowID) where thumbnails[id] == nil {
            if let cached = WindowPreviewProvider.shared.cachedPreview(for: id) { thumbnails[id] = cached }
        }
        return WindowPreviewProvider.shared.refreshPreviews(
            for: items, maxPixelSize: 480, excludedAppsKey: DefaultsKey.windowPreviewExcludedApps
        ) { id, image in
            MainActor.assumeIsolated { UkishimaDockWindows.shared.thumbnails[id] = image }
        }
    }

    /// Brings the window forward, restoring it when it is minimized.
    func show(_ item: SwitcherItem) {
        WindowActivator.activate(item)
        refreshSoon()
    }

    /// What a click on an app in the dock does, as in the system dock:
    /// open it, bring back a hidden app or its minimized windows, or ask a
    /// running app without windows for a new one.
    func open(_ app: UkishimaDockApp) {
        guard let running = app.running, !running.isTerminated else {
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        if running.isHidden { running.unhide() }
        let list = windows(of: running.processIdentifier)
        if !list.isEmpty, list.allSatisfy(\.isMinimized), let first = list.first {
            show(first)
        } else if list.isEmpty, Permissions.shared.accessibility {
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            running.activate()
        }
    }
}
