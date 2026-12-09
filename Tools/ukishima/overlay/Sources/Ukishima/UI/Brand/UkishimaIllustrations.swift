// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// Ukishima's line drawings. The PNGs hold black lines on transparency and
/// are tinted at runtime: indigo ink on light surfaces, warm paper on dark ones.
enum UkishimaIllustration: String {
    case splash
    case ichibaHeader = "ichiba-header"
    case settings
    case menuHeader = "menu-header"
    case tourMenuBar = "tour-menubar"
    case tourIsland = "tour-island"
    case tourDock = "tour-dock"
    case tourWidgets = "tour-widgets"
    case tourToolbar = "tour-toolbar"
    case tourTools = "tour-tools"
    case tourFeatures = "tour-features"
    case tourPermissions = "tour-permissions"

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor var image: NSImage? {
        if let hit = Self.cache[rawValue] { return hit }
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "png", subdirectory: "Illustrations"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        Self.cache[rawValue] = image
        return image
    }
}

/// One tinted drawing. Missing files draw nothing, so a build without the
/// resources still runs.
struct UkishimaLineArt: View {
    let art: UkishimaIllustration
    var strength: Double = 1
    var fill = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let image = art.image {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .foregroundStyle(UkishimaLineArt.ink(scheme))
                .opacity(strength)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.910, green: 0.882, blue: 0.827)
            : Color(red: 0.212, green: 0.314, blue: 0.498)
    }
}

// MARK: - Menu bar panel

enum UkishimaMenuArt {
    /// Header height with the drawing; the core header is 36 pt.
    static let height: CGFloat = 80
    /// What the panel adds to its fixed chrome for the taller header.
    static let extraHeight: CGFloat = height - 36
}

/// Wraps the panel header: the brand mark stays on top, the drawing sits
/// below it and fades out at both sides.
struct UkishimaMenuHeader<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: UkishimaMenuArt.height, alignment: .top)
            .background {
                GeometryReader { proxy in
                    UkishimaLineArt(art: .menuHeader, strength: 0.75, fill: true)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                        .clipped()
                        .mask(
                            LinearGradient(stops: [.init(color: .clear, location: 0),
                                                   .init(color: .black, location: 0.08),
                                                   .init(color: .black, location: 0.92),
                                                   .init(color: .clear, location: 1)],
                                           startPoint: .leading, endPoint: .trailing)
                        )
                }
            }
    }
}

// MARK: - About

/// The landscape behind the About card: hills and the pavilion along the
/// bottom, a branch in the top corner, the middle stays clear for the text.
struct UkishimaAboutBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            UkishimaLineArt(art: .settings, strength: 0.55, fill: true)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                .clipped()
        }
    }
}

// MARK: - Ichiba

/// The market street beside the Ichiba title, at a fixed height.
struct UkishimaIchibaBanner: View {
    var body: some View {
        UkishimaLineArt(art: .ichibaHeader, strength: 0.85)
            .frame(minWidth: 0, maxWidth: 150 * aspect, maxHeight: 150, alignment: .bottomTrailing)
    }

    private var aspect: CGFloat {
        guard let size = UkishimaIllustration.ichibaHeader.image?.size, size.height > 0 else { return 2.17 }
        return size.width / size.height
    }
}

// MARK: - Welcome tour

/// The tour window. It opens once by itself: on a fresh install after the
/// first setup (features and permissions), otherwise on the next start.
/// The About page opens it again at any time.
@MainActor
final class UkishimaWelcome: NSObject, NSWindowDelegate {
    static let shared = UkishimaWelcome()
    private static let shownKey = "ukishimaWelcomeShown"
    private var window: NSWindow?
    private var keepsAppRegular = false

    func showIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: DefaultsKey.hasOnboarded),
              !defaults.bool(forKey: Self.shownKey) else { return }
        defaults.set(true, forKey: Self.shownKey)
        // Let the menu bar item and the dock settle first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated { self?.show() }
        }
    }

    func show() {
        // A fresh view each time, so the tour starts at the first step.
        UserDefaults.standard.set(0, forKey: "ukishimaTourStep")
        let host = NSHostingController(rootView: UkishimaTourView(finish: { [weak self] in self?.window?.close() }))
        host.sizingOptions = []
        if let window {
            window.contentViewController = host
        } else {
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            self.window = window
        }
        window?.setContentSize(NSSize(width: 820, height: 640))
        window?.center()
        if !keepsAppRegular {
            keepsAppRegular = true
            WindowActivationPolicy.retain()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if keepsAppRegular {
            keepsAppRegular = false
            WindowActivationPolicy.release()
        }
    }
}
