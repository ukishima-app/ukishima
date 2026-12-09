#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jakob Benkner
#
# Turns an upstream checkout into the Ukishima source tree.
# Usage: python3 rebrand.py <upstream-checkout> <output-dir>
# The output dir is replaced completely. Run it again after every upstream update.

import json
import os
import re
import shutil
import sys

REPO = "ukishima-app/ukishima"
BUNDLE_ID = "de.jblab.ukishima"
WEBSITE = "https://jblab.de"
VERSION = "0.1.0"
BUILD = "1"
MIN_MACOS = "26.0"

# Removed from the copy: upstream history, docs, media, release tooling and
# project files that describe the upstream project rather than this one.
DROP = {
    ".git", ".github", "docs", "ReleaseAssets", "CHANGELOG.md", "README.md",
    "CONTRIBUTING.md", "SECURITY.md", "SUPPORT.md", "TRADEMARKS.md",
}

# Upstream release tooling Ukishima does not use: signing with a Developer ID,
# notarizing, disk images and demo GIFs. The build itself needs none of it.
DROP_PATHS = {
    "Tools/MakeDMGBackground.swift", "Tools/MakeGIF.swift", "Tools/check-lyrics-live.py",
    "Tools/ci-setup-signing.sh", "Tools/make-dmg.sh", "Tools/notarize.sh",
}

# Order matters: the most specific patterns first.
REPLACEMENTS = [
    ("https://github.com/vorssaint/vorssaint-utils", f"https://github.com/{REPO}"),
    ("vorssaintapp/vorssaint-utils", REPO),
    ("vorssaint/vorssaint-utils", REPO),
    ("screenshots.vorssaint.com", "screenshots.invalid"),
    ("vorssaint.com", "jblab.de"),
    ("com.vorssaint.utils", BUNDLE_ID),
    ("com.vorssaint", BUNDLE_ID),
    ("vorss.tests.", "ukishima.tests."),
    ("vorssaint-utils", "ukishima"),
    ("VORSSAINT", "UKISHIMA"),
    ("Vorssaint", "Ukishima"),
    ("vorssaint", "ukishima"),
]

# Lines that carry the upstream copyright stay untouched (GPL requirement).
KEEP_LINE = re.compile(r"Copyright \(C\).*Vorssaint|SPDX-FileCopyrightText.*Vorssaint")

BINARY_EXT = {".png", ".jpg", ".jpeg", ".gif", ".mp4", ".mov", ".icns", ".dylib",
              ".a", ".o", ".pdf", ".zip", ".caf", ".aiff", ".wav", ".mp3", ".ttf",
              ".otf", ".car", ".heic", ".webp", ".tiff"}


def replace_text(text):
    out = []
    for line in text.splitlines(keepends=True):
        if KEEP_LINE.search(line):
            out.append(line)
            continue
        for old, new in REPLACEMENTS:
            line = line.replace(old, new)
        out.append(line)
    return "".join(out)


def rename(name):
    for old, new in REPLACEMENTS:
        name = name.replace(old, new)
    return name


def copy_tree(src, dst):
    for root, dirs, files in os.walk(src):
        rel = os.path.relpath(root, src)
        if rel == ".":
            dirs[:] = [d for d in dirs if d not in DROP]
            files = [f for f in files if f not in DROP]
        files = [f for f in files if os.path.normpath(os.path.join(rel, f)) not in DROP_PATHS]
        target_root = dst if rel == "." else os.path.join(dst, *[rename(p) for p in rel.split(os.sep)])
        os.makedirs(target_root, exist_ok=True)
        for f in files:
            s = os.path.join(root, f)
            t = os.path.join(target_root, rename(f))
            if os.path.islink(s):
                os.symlink(os.readlink(s), t)
                continue
            if f == "LICENSE" or os.path.splitext(f)[1].lower() in BINARY_EXT:
                shutil.copy2(s, t)
                continue
            try:
                with open(s, encoding="utf-8") as fh:
                    text = fh.read()
            except UnicodeDecodeError:
                shutil.copy2(s, t)
                continue
            with open(t, "w", encoding="utf-8") as fh:
                fh.write(replace_text(text))
            shutil.copymode(s, t)


# Every file of the Vorssaint core that Ukishima changes. Ukishima's own code
# lives in its own files; the core only gets small hooks that call into it, so
# security fixes from Vorssaint arrive unchanged everywhere else.
HOOK_FILES = {
    "Package.swift", "build.sh", ".gitignore",
    "Resources/Info.plist", "Resources/FinderNewFileExtension/Info.plist",
    "Sources/Ukishima/Core/AppInfo.swift",
    "Sources/Ukishima/Core/FeatureCatalog.swift",
    "Sources/Ukishima/Core/NotchEditorStrings.swift",
    "Sources/Ukishima/Services/Notch/NotchSupport.swift",
    "Sources/Ukishima/UI/Notch/NotchView.swift",
    "Sources/Ukishima/UI/Settings/NotchContentEditor.swift",
    "Sources/Ukishima/UI/Settings/NotchSettings.swift",
    "Sources/Ukishima/App/AppDelegate.swift",
    "Sources/Ukishima/Services/Update/UpdateService.swift",
    "Sources/Ukishima/UI/Settings/SettingsView.swift",
    "Sources/Ukishima/UI/Settings/FeatureVisibilitySupport.swift",
    "Sources/Ukishima/UI/Settings/SettingsDirectory.swift",
    "Sources/Ukishima/UI/MenuPanel/MenuPanelView.swift",
    "Sources/Ukishima/UI/Onboarding/OnboardingView.swift",
    "Sources/Ukishima/Services/Notch/NotchMascotSupport.swift",
    "Sources/Ukishima/UI/Notch/NotchMascotView.swift",
    "Sources/Ukishima/Core/NotchMascotStrings.swift",
    "Tests/NotchMascotTests.swift",
}
# Core files the overlay may replace outright: texts and brand images only.
OVERLAY_REPLACES = {
    "README.md", "CHANGELOG.md",
    "Resources/Brand/AppIcon-Default.png", "Resources/Brand/logo.png",
    "Resources/Brand/AppIcon.icon/icon.json",
    "Resources/Brand/AppIcon.icon/Assets/ukishima-brandmark.svg",
}
TOUCHED = {}
DST = ""


def patch(path, pairs):
    rel = os.path.relpath(path, DST)
    if rel not in HOOK_FILES:
        sys.exit(f"rebrand: {rel} ist kein freigegebener Haken im Vorssaint-Kern. "
                 "Eigenen Code bitte in eigene Dateien unter overlay/ legen.")
    TOUCHED[rel] = TOUCHED.get(rel, 0) + len(pairs)
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    for pattern, new in pairs:
        text, n = re.subn(pattern, new, text)
        if n == 0:
            sys.exit(f"rebrand: Muster nicht gefunden in {path}: {pattern}")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)


def main():
    if len(sys.argv) != 3:
        sys.exit("Aufruf: python3 rebrand.py <upstream-checkout> <ziel>")
    global DST
    src, dst = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    DST = dst
    keep = os.path.join(os.path.dirname(os.path.abspath(__file__)), "overlay")
    if os.path.exists(dst):
        shutil.rmtree(dst)
    copy_tree(src, dst)

    app = os.path.join(dst, "Sources", "Ukishima", "Core", "AppInfo.swift")
    patch(app, [
        (r'static let copyright = "[^"]*"', 'static let copyright = "© 2026 Jakob Benkner · jblab.de · auf Basis von Vorssaint"'),
        (r'static let websiteURL = URL\(string: "[^"]*"\)!', f'static let websiteURL = URL(string: "{WEBSITE}")!'),
        # Donations go to the Vorssaint team, whose work Ukishima is built on.
        (r'static let coffeeURL = URL\(string: "[^"]*"\)!', 'static let coffeeURL = URL(string: "https://buymeacoffee.com/vorssaint")!'),
        (r'static let discordURL = URL\(string: "[^"]*"\)!', f'static let discordURL = URL(string: "{WEBSITE}")!'),
        (r'static let socialURL = URL\(string: "[^"]*"\)!', f'static let socialURL = URL(string: "{WEBSITE}")!'),
    ])
    patch(os.path.join(dst, "Resources", "Info.plist"), [
        (r"(<key>CFBundleShortVersionString</key>\s*<string>)[^<]*", rf"\g<1>{VERSION}"),
        (r"(<key>CFBundleVersion</key>\s*<string>)[^<]*", rf"\g<1>{BUILD}"),
    ])

    # Never touch other apps in /Applications during install.
    # Minimum macOS for Ukishima.
    patch(os.path.join(dst, "build.sh"), [
        (r'for legacy in "Vorss:Vorss" "Ukishima Utils:UkishimaUtils"; do', "for legacy in; do"),
        (r'TARGET="arm64-apple-macosx14\.0"', f'TARGET="arm64-apple-macosx{MIN_MACOS}"'),
        (r"--minimum-deployment-target 14\.0", f"--minimum-deployment-target {MIN_MACOS}"),
        # The process-tap weak-import check only protects macOS 14.0/14.1 launches.
        (r'xcrun dyld_info -imports "build/\$EXECUTABLE" \| awk -f Tests/AudioTapImports\.awk',
         "# Process-tap weak-import check skipped: Ukishima requires macOS 26."),
    ])
    patch(os.path.join(dst, "Package.swift"), [
        (r"\.macOS\(\.v14\)", f'.macOS("{MIN_MACOS}")'),
    ])
    patch(os.path.join(dst, "Resources", "Info.plist"), [
        (r"(<key>LSMinimumSystemVersion</key>\s*<string>)14\.0", rf"\g<1>{MIN_MACOS}"),
    ])
    patch(os.path.join(dst, "Resources", "FinderNewFileExtension", "Info.plist"), [
        (r"(<key>LSMinimumSystemVersion</key>\s*<string>)14\.0", rf"\g<1>{MIN_MACOS}"),
    ])

    # Features Ukishima does not ship: never available, hidden from the Features page.
    patch(os.path.join(dst, "Sources", "Ukishima", "Core", "FeatureCatalog.swift"), [
        (r"(    func isAvailable\(in defaults: UserDefaults\) -> Bool \{\n)(        defaults\.bool\(forKey: availabilityKey\))",
         r"    /// Features removed from Ukishima.\n    static let removedInUkishima: Set<AppFeature> = []\n\n\1        if Self.removedInUkishima.contains(self) { return false }\n        return defaults.bool(forKey: availabilityKey)"),
        (r"allCases\.filter \{ \$0\.group == group \}",
         "allCases.filter { $0.group == group && !removedInUkishima.contains($0) }"),
    ])

    # Widgets page in the island.
    ui = os.path.join(dst, "Sources", "Ukishima")
    patch(os.path.join(ui, "Services", "Notch", "NotchSupport.swift"), [
        # The overview leads the pages, so a new install opens on it.
        (r"case (controls, mixer, music, clipboard, captures, files, system, tools, calendar, notifications, timer, camera, downloads, scratchpad, agents, watch)\n",
         r"case widgets, \1\n"),
        (r'(        case \.watch: return "eye"\n)', r'\1        case .widgets: return "house"\n'),
        (r'(        case \.watch: return "o"\n)', r'\1        case .widgets: return "u"\n'),
        (r"(        case \.watch: return AppFeature\.notchWatch\.isAvailable\(in: defaults\)\n)",
         r"\1        case .widgets: return true\n"),
        (r"\.scratchpad, \.watch:\n(\s+)contentHeight = budget", r".scratchpad, .watch, .widgets:\n\1contentHeight = budget"),
    ])
    patch(os.path.join(ui, "UI", "Notch", "NotchView.swift"), [
        (r"(            case \.watch: NotchWatchView\(size: pageSize\)\n)",
         r"\1            case .widgets: NotchWidgetsView(size: pageSize)\n"),
        (r"(        case \.watch: return FeatureStrings\.notchWatch\(language\)\.title\n)",
         r'\1        case .widgets: return "Übersicht"\n'),
    ])
    patch(os.path.join(ui, "UI", "Settings", "NotchContentEditor.swift"), [
        (r"(        case \.watch: NotchWatchView\(size: size\)\n)",
         r"\1        case .widgets: NotchWidgetsView(size: size)\n"),
        (r"(        case \.watch: return \.purple\n)", r"\1        case .widgets: return .indigo\n"),
    ])
    patch(os.path.join(ui, "Core", "NotchEditorStrings.swift"), [
        (r"(        case \.watch: return watchSummary\n)", r'\1        case .widgets: return "Musik, Widgets, Monat und Termine"\n'),
    ])
    patch(os.path.join(ui, "UI", "Settings", "NotchSettings.swift"), [
        (r"(        case \.mixer, \.system, \.tools:\n\s+EmptyView\(\)\n)",
         r"        case .widgets:\n            UkishimaWidgetSettingsControls()\n\1"),
        (r"case \.controls, \.music, \.captures, \.system: return nil", "case .controls, .music, .captures, .system, .widgets: return nil"),
    ])

    # .jbwidget packages open in Ukishima.
    patch(os.path.join(ui, "App", "AppDelegate.swift"), [
        (r"(    func application\(_ application: NSApplication, open urls: \[URL\]\) \{\n)        FinderNewFileService\.handleOpenURLs\(urls\)\n",
         r"\1        let widgetPackages = urls.filter(UkishimaWidgetInstaller.isWidgetPackage)\n"
         r"        if !widgetPackages.isEmpty { UkishimaWidgetInstaller.install(widgetPackages) }\n"
         r"        let others = urls.filter { !UkishimaWidgetInstaller.isWidgetPackage($0) }\n"
         r"        if !others.isEmpty { FinderNewFileService.handleOpenURLs(others) }\n"),
    ])
    # The Ukishima dock starts with the app.
    patch(os.path.join(ui, "App", "AppDelegate.swift"), [
        (r"(        GlobalShortcut\.startObservingKeyboardLayout\(\)\n)",
         r"\1        MainActor.assumeIsolated {\n            UkishimaDockController.shared.start()\n            UkishimaLauncherController.shared.start()\n        }\n"),
    ])

    # Ichiba, the widget market, from the menu bar menu and the app menu.
    patch(os.path.join(ui, "App", "AppDelegate.swift"), [
        (r"(        let settingsItem = NSMenuItem\(title: strings\.menuSettings, action: #selector\(menuOpenSettings\), keyEquivalent: \",\"\)\n        settingsItem\.target = self\n        menu\.addItem\(settingsItem\)\n)",
         r'\1\n        let ichibaItem = NSMenuItem(title: "Ichiba 市場", action: #selector(menuOpenIchiba), keyEquivalent: "")\n'
         r"        ichibaItem.target = self\n        menu.addItem(ichibaItem)\n"
         r"        menu.addItem(MainActor.assumeIsolated { UkishimaLauncherController.shared.menuItem() })\n"
         r"        menu.addItem(MainActor.assumeIsolated { UkishimaDockMenu.shared.menuItem() })\n"
         r"        if let finder = MainActor.assumeIsolated({ UkishimaPermissionMenu.shared.finderItem() }) { menu.addItem(finder) }\n"),
        (r"(        settings\.target = self\n        appMenu\.addItem\(settings\)\n)",
         r'\1        let ichiba = NSMenuItem(title: "Ichiba 市場", action: #selector(menuOpenIchiba), keyEquivalent: "")\n'
         r"        ichiba.target = self\n        appMenu.addItem(ichiba)\n"),
        (r"(    @objc private func menuOpenSettings\(\) \{\n        openSettingsWindow\(\)\n    \}\n)",
         r"\1\n    @MainActor @objc private func menuOpenIchiba() {\n        IchibaWindowController.shared.show()\n    }\n"),
    ])
    # Without a release on GitHub the update check says "up to date"
    # instead of failing with a bare dash.
    patch(os.path.join(ui, "Services", "Update", "UpdateService.swift"), [
        (r"dataTask\(with: request\) \{ \[weak self\] data, _, error in",
         r"dataTask(with: request) { [weak self] data, response, error in"),
        (r"(                guard !releases\.isEmpty else \{\n                    self\.availableNotes = nil\n)"
         r"                    self\.state = \.failed\(error\?\.localizedDescription \?\? \"-\"\)\n",
         r"\1                    self.state = UkishimaUpdateCheck.state(for: response, error: error)\n"),
    ])
    # The About page shows the name in Japanese and explains it.
    patch(os.path.join(ui, "UI", "Settings", "SettingsView.swift"), [
        (r"                Text\(AppInfo\.name\)\n                    \.font\(\.title2\.bold\(\)\)\n",
         r"                UkishimaAboutTitle()\n"),
        (r"(            Section \{\n                aboutContent\n            \}\n)",
         r"\1\n            UkishimaNameSection()\n"),
    ])
    # The Ukishima dock gets a settings page of its own, under the basics.
    patch(os.path.join(ui, "UI", "Settings", "FeatureVisibilitySupport.swift"), [
        (r"(    case shortcuts, advanced, about, releaseNotes, support)\n", r"\1, ukishimaDock\n"),
        (r"(        case \.general, \.features, \.shortcuts, \.advanced, \.about, \.releaseNotes, \.support)(:)",
         r"\1, .ukishimaDock\2"),
    ])
    patch(os.path.join(ui, "UI", "Settings", "SettingsView.swift"), [
        (r"(        case \.about: AboutSettings\(\)\n)", r"        case .ukishimaDock: UkishimaDockSettingsPage()\n\1"),
        # The support page points to the Vorssaint team.
        (r"case \.support: SupportSettings\(\)", "case .support: UkishimaSupportPage()"),
    ])
    patch(os.path.join(ui, "UI", "Settings", "SettingsDirectory.swift"), [
        (r"items: Array\(core\.prefix\(3\)\) \+ island \+ Array\(core\.dropFirst\(3\)\)",
         r"items: Array(core.prefix(3)) + island + [UkishimaDockSidebar.item] + Array(core.dropFirst(3))"),
    ])
    # Ukishima's line drawings: bundled, behind the menu panel header,
    # and a welcome window on the first start.
    patch(os.path.join(dst, "build.sh"), [
        (r'(cp -R Resources/FinderNewFileTemplates "\$STAGE/Contents/Resources/"\n)',
         r'\1[ -d Resources/Illustrations ] && cp -R Resources/Illustrations "$STAGE/Contents/Resources/"\n'),
    ])
    patch(os.path.join(ui, "UI", "MenuPanel", "MenuPanelView.swift"), [
        (r"(    private var header: some View \{\n)        MenuPanelHeader\(\)\n",
         r"\1        UkishimaMenuHeader { MenuPanelHeader() }\n"),
        (r"return 180 \+ bannerHeight", "return 180 + UkishimaMenuArt.extraHeight + bannerHeight"),
    ])
    patch(os.path.join(ui, "App", "AppDelegate.swift"), [
        (r"(            UkishimaLauncherController\.shared\.start\(\)\n)",
         r"\1            UkishimaWelcome.shared.showIfNeeded()\n"),
        # The first setup is the tour, with language, features and permissions in it.
        (r"NSHostingController\(rootView: OnboardingView\(mode: mode\) \{ \[weak self\] in\n",
         r"NSHostingController(rootView: UkishimaTourView(onboarding: true) { [weak self] in\n"),
        (r"(            self\?\.markOnboardingComplete\(\)\n            self\?\.onboardingWindow\?\.close\(\)\n)",
         r'\1            UserDefaults.standard.set(true, forKey: "ukishimaWelcomeShown")\n'),
    ])
    # The tour shows the core setup's feature and permission forms.
    patch(os.path.join(ui, "UI", "Onboarding", "OnboardingView.swift"), [
        (r"private struct PurposeStep: View", "struct PurposeStep: View"),
        (r"private struct SelectedPermissionsStep: View", "struct SelectedPermissionsStep: View"),
    ])
    # A third companion style: the cat. Drawing lives in UkishimaCatMascot.swift.
    patch(os.path.join(ui, "Services", "Notch", "NotchMascotSupport.swift"), [
        (r"(enum NotchMascotStyle: String, CaseIterable, Identifiable \{\n    case minimal, robot)\n",
         r"\1, cat\n"),
        (r"(    var face: NotchMascotFaceLayout \{\n)",
         r"\1        if style == .cat { return UkishimaCatMascot.face }\n"),
        (r"(    static func figureOffset\(_ look: NotchMascotLook\) -> CGFloat \{\n)",
         r"\1        if look.style == .cat { return UkishimaCatMascot.figureOffset }\n"),
        # An eighth color, nearly black, with amber eyes.
        (r"(    case pearl, lemon, peach, rose, lilac, sky, mint)\n", r"\1, night\n"),
        (r"(        case \.mint: return NotchMascotColor\(red: 0\.72, green: 0\.97, blue: 0\.86\)\n)",
         r"\1        case .night: return UkishimaCatMascot.nightLight\n"),
        (r"(        case \.mint: return NotchMascotColor\(red: 0\.40, green: 0\.83, blue: 0\.66\)\n)",
         r"\1        case .night: return UkishimaCatMascot.nightShade\n"),
    ])
    patch(os.path.join(ui, "UI", "Notch", "NotchMascotView.swift"), [
        (r"(        for layer in \[ears, antenna, bulb, visor\] \{ layer\.isHidden = !robot \}\n)",
         r"\1        UkishimaCatMascot.dress(tilter, above: fill, fillMask: fillMask, eyes: [leftEye, rightEye], look: look, size: size, scale: scale)\n"),
    ])
    patch(os.path.join(ui, "Core", "NotchMascotStrings.swift"), [
        (r"style == \.robot \? robot : minimal\n",
         "style == .robot ? robot : (style == .cat ? UkishimaCatMascot.title : minimal)\n"),
        (r"(    func palette\(_ palette: NotchMascotPalette\) -> String \{\n        switch palette \{\n)",
         r"\1        case .night: return UkishimaCatMascot.nightTitle\n"),
    ])
    patch(os.path.join(dst, "Tests", "NotchMascotTests.swift"), [
        (r"(                    let figure: CGRect\n)                    if style == \.robot \{",
         r"\1                    if style == .cat {\n                        figure = UkishimaCatMascot.bounds(size: size)\n                    } else if style == .robot {"),
        (r"(NotchMascotPalette\.allCases\.map[^\n]*\)\.count) == 7", r"\1 == 8"),
    ])
    # The About card shows the landscape drawing behind it.
    patch(os.path.join(ui, "UI", "Settings", "SettingsView.swift"), [
        (r"(        \.frame\(maxWidth: \.infinity\)\n        \.padding\(\.vertical, 20\)\n)(    \}\n\}\n\n// MARK: - Release notes)",
         r"\1        .background(UkishimaAboutBackdrop())\n\2"),
    ])
    # No news, highlight or support windows from the core after updates.
    patch(os.path.join(ui, "App", "AppDelegate.swift"), [
        (r"(    private func presentUpdateIntros\(\) \{\n)        if showWhatsNewIfNeeded\(\) \{ return \}\n        if showUpdateHighlightsIfNeeded\(\) \{ return \}\n        if !AppInfo\.isBeta \{\n            if showSupportUpdateIntroIfNeeded\(\) \{ return \}\n            if showUpdateShowcaseIntroIfNeeded\(\) \{ return \}\n        \}\n",
         r"\1        // Ukishima shows none of the core's news, highlight or support windows.\n"),
    ])
    patch(os.path.join(ui, "UI", "Settings", "SettingsView.swift"), [
        (r"                Button\(l10n\.s\.reviewHighlights\) \{\n                    appDelegate\(\)\?\.showUpdateHighlights\(isReview: true\)\n                \}\n", ""),
    ])
    # In the system dock, Ukishima's own icon switches back to the Ukishima dock.
    patch(os.path.join(ui, "App", "AppDelegate.swift"), [
        (r"(    func applicationShouldHandleReopen\(_ sender: NSApplication, hasVisibleWindows flag: Bool\) -> Bool \{\n)",
         r"\1        if MainActor.assumeIsolated({ UkishimaDockSwitch.handleReopen() }) { return false }\n"),
    ])
    widget_doc_type = (
        "\t<key>CFBundleDocumentTypes</key>\n\t<array>\n\t\t<dict>\n"
        "\t\t\t<key>CFBundleTypeName</key>\n\t\t\t<string>Ukishima-Widget</string>\n"
        "\t\t\t<key>CFBundleTypeRole</key>\n\t\t\t<string>Viewer</string>\n"
        "\t\t\t<key>LSHandlerRank</key>\n\t\t\t<string>Owner</string>\n"
        "\t\t\t<key>LSItemContentTypes</key>\n\t\t\t<array><string>de.jblab.ukishima.widget</string></array>\n"
        "\t\t</dict>\n\t</array>\n"
    )
    widget_uti = (
        "\t\t<dict>\n"
        "\t\t\t<key>UTTypeIdentifier</key>\n\t\t\t<string>de.jblab.ukishima.widget</string>\n"
        "\t\t\t<key>UTTypeDescription</key>\n\t\t\t<string>Ukishima-Widget</string>\n"
        "\t\t\t<key>UTTypeConformsTo</key>\n\t\t\t<array><string>public.data</string><string>public.archive</string></array>\n"
        "\t\t\t<key>UTTypeTagSpecification</key>\n\t\t\t<dict>\n"
        "\t\t\t\t<key>public.filename-extension</key>\n\t\t\t\t<array><string>jbwidget</string></array>\n"
        "\t\t\t</dict>\n\t\t</dict>\n"
    )
    patch(os.path.join(dst, "Resources", "Info.plist"), [
        (r"(\t<key>CFBundleURLTypes</key>\n)", lambda m: widget_doc_type + m.group(1)),
        (r"(\t<key>UTExportedTypeDeclarations</key>\n\t<array>\n)", lambda m: m.group(1) + widget_uti),
        (r"(<key>NSHumanReadableCopyright</key>\s*<string>)[^<]*", r"\g<1>© 2026 Jakob Benkner · jblab.de"),
    ])
    patch(os.path.join(dst, ".gitignore"), [
        (r"\Z", "\n# Ukishima\nbuild-log.txt\n*.jbwidget\n"),
    ])

    # Own files (NOTICE, README, CHANGELOG, brand assets) override the copy.
    if os.path.isdir(keep):
        for root, _, files in os.walk(keep):
            for f in files:
                rel = os.path.relpath(os.path.join(root, f), keep)
                if os.path.exists(os.path.join(dst, rel)) and rel not in OVERLAY_REPLACES:
                    sys.exit(f"rebrand: overlay/{rel} würde eine Kern-Datei von Vorssaint ersetzen. "
                             "Stattdessen einen kleinen Haken über patch() setzen.")
        shutil.copytree(keep, dst, dirs_exist_ok=True)

    # The icon project points at the brand mark by file name.
    icon_json = os.path.join(dst, "Resources", "Brand", "AppIcon.icon", "icon.json")
    if os.path.exists(icon_json):
        with open(icon_json, encoding="utf-8") as fh:
            data = json.load(fh)
        for group in data.get("groups", []):
            for layer in group.get("layers", []):
                layer["image-name"] = "ukishima-brandmark.svg"
                layer["name"] = "Ukishima-BrandMark"
        with open(icon_json, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2)
        assets = os.path.join(dst, "Resources", "Brand", "AppIcon.icon", "Assets")
        for f in os.listdir(assets):
            if f != "ukishima-brandmark.svg":
                os.remove(os.path.join(assets, f))

    # The script and its overlay travel with the tree, for later upstream updates.
    here = os.path.dirname(os.path.abspath(__file__))
    shutil.copytree(here, os.path.join(dst, "Tools", "ukishima"), dirs_exist_ok=True,
                    ignore=shutil.ignore_patterns("__pycache__"))

    # The hook list, by upstream path, for update-upstream.sh.
    with open(os.path.join(dst, "Tools", "ukishima", "HOOKS"), "w", encoding="utf-8") as fh:
        for rel in sorted(TOUCHED):
            fh.write(rel.replace("Ukishima", "Vorssaint") + "\n")
    print(f"rebrand: {len(TOUCHED)} Kern-Dateien mit Ukishima-Haken ({sum(TOUCHED.values())} Stellen), "
          "alle anderen Dateien nur umbenannt.")
    print(f"rebrand: fertig -> {dst}")


if __name__ == "__main__":
    main()
