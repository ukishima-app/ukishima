// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// The Ichiba window (市場, market): browse, install, update and remove widgets.
@MainActor
final class IchibaWindowController: NSObject, NSWindowDelegate {
    static let shared = IchibaWindowController()

    let model = IchibaModel()
    private var window: NSWindow?
    private var keepsAppRegular = false

    /// Opens the window on `tab`; with `detail`, straight on that widget.
    func show(tab: IchibaTab = .widgets, detail: String? = nil) {
        UkishimaWidgetStore.shared.reload()
        UkishimaWebAppWindows.shared.placeMiniWidgets()
        model.tab = tab
        // Plain opening starts on Ukishima's own widgets; a tab or a widget asked for wins.
        model.ukishimaCategory = tab == .widgets && detail == nil ? "" : nil
        model.query = ""
        model.path = detail.map { [$0] } ?? []
        // A freshly installed app shows among the apps under "Installiert".
        if let detail { model.installedKind = UkishimaWidgetStore.shared.apps.contains { $0.id == detail } ? .apps : .widgets }
        if window == nil {
            let host = NSHostingController(rootView: IchibaView(model: model))
            host.sizingOptions = []
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.title = "Ichiba 市場"
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 1120, height: 760))
            window.contentMinSize = NSSize(width: 760, height: 520)
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            window.center()
            self.window = window
        }
        if !keepsAppRegular {
            keepsAppRegular = true
            WindowActivationPolicy.retain()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        Task { await model.loadIfNeeded() }
    }

    func windowWillClose(_ notification: Notification) {
        if keepsAppRegular {
            keepsAppRegular = false
            WindowActivationPolicy.release()
        }
    }
}
