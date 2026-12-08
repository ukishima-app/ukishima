// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// AppKit describes a non-activating panel as a system dialog, which tiling
/// window managers track and list on whichever space is current. The shared
/// panel class is compiled here and created deferred, so no window is shown;
/// each floating surface's own file is read for the class it builds.
enum OverlayPanelTests {
    static func run(_ suite: TestSuite) {
        // The Clipboard History window keeps a title bar strip to drag it by.
        for style: NSWindow.StyleMask in [[.borderless, .nonactivatingPanel],
                                          [.titled, .closable, .fullSizeContentView, .nonactivatingPanel]] {
            let overlay = OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                                       styleMask: style, backing: .buffered, defer: true)
            suite.expect(overlay.accessibilitySubrole() == .unknown,
                         "a floating overlay describes itself as an undescribed window, so window managers skip it")
            suite.expect(overlay.accessibilityRole() == .window && overlay.isAccessibilityElement(),
                         "a floating overlay stays an accessible window for assistive technology")
        }

        // HUDs, previews, pickers and the menu's positioning helper: none is a
        // document window, and each floats over other apps' windows.
        let surfaces = [
            "Sources/Ukishima/App/AppDelegate.swift",
            "Sources/Ukishima/UI/PermissionGuideOverlay.swift",
            "Sources/Ukishima/UI/QuitProtection/QuitProtectionHUD.swift",
            "Sources/Ukishima/Services/QuickTools/QuickToolHUD.swift",
            "Sources/Ukishima/Services/QuickTools/CaptureRegionGuide.swift",
            "Sources/Ukishima/Services/QuickTools/QuickLauncherService.swift",
            "Sources/Ukishima/Services/QuickTools/CameraPreviewService.swift",
            "Sources/Ukishima/Services/QuickTools/RecentCaptureService.swift",
            "Sources/Ukishima/Services/QuickTools/ScreenshotSelectionController.swift",
            "Sources/Ukishima/Services/QuickTools/ScreenshotQuickPreviewController.swift",
            "Sources/Ukishima/Services/QuickTools/ScreenshotPinController.swift",
            "Sources/Ukishima/Services/QuickTools/QRResultController.swift",
            "Sources/Ukishima/Services/QuickTools/ScratchpadService.swift",
            "Sources/Ukishima/Services/Snippets/SnippetLibraryService.swift",
            "Sources/Ukishima/Services/Clipboard/ClipboardHistoryService.swift",
            "Sources/Ukishima/Services/CommandBar/CommandBarService.swift",
            "Sources/Ukishima/Services/Switcher/AppSwitcher.swift",
            "Sources/Ukishima/Services/RadialMenu/RadialMenuService.swift",
            "Sources/Ukishima/Services/RadialMenu/RadialNowPlayingService.swift",
            "Sources/Ukishima/Services/DockPreview/DockPreviewService.swift",
            "Sources/Ukishima/Services/WindowLayout/WindowLayoutService.swift",
            "Sources/Ukishima/Services/DiskImageInstaller/DiskImageInstallerService.swift",
            "Sources/Ukishima/Services/Finder/FinderCutPaste.swift",
            "Sources/Ukishima/Services/Display/BrightnessOSD.swift",
            "Sources/Ukishima/Services/CleaningMode/CleaningModeManager.swift",
            "Sources/Ukishima/Services/Recorder/RecorderIndicator.swift",
        ]
        for path in surfaces {
            let source = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            suite.expect(source.range(of: #"\bOverlayPanel\(contentRect|:\s*OverlayPanel\b"#,
                                      options: .regularExpression) != nil
                         && !source.contains("NSPanel(contentRect")
                         && source.range(of: #"class \w+:\s*NSPanel\b"#, options: .regularExpression) == nil,
                         "\(path) builds its floating panels as overlays, which window managers do not list")
        }
    }
}
