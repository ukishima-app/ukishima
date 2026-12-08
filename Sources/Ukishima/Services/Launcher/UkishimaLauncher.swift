// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI

/// One entry in the launcher: an app, or a folder of apps.
struct UkishimaLauncherItem: Identifiable, Hashable {
    let url: URL
    let name: String
    var children: [UkishimaLauncherItem] = []
    var isFolder: Bool { !children.isEmpty }
    var id: String { url.path }
}

/// The apps in the usual places, read once per opening.
enum UkishimaLauncherCatalog {
    static func load() -> [UkishimaLauncherItem] {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                     home.appendingPathComponent("Applications")]
        var seen = Set<String>()
        var items: [UkishimaLauncherItem] = []
        var folders: [String: UkishimaLauncherItem] = [:]
        for root in roots {
            for entry in contents(of: root) {
                if entry.pathExtension == "app" {
                    guard seen.insert(entry.lastPathComponent).inserted else { continue }
                    items.append(app(entry))
                } else if isDirectory(entry) {
                    let apps = contents(of: entry).filter { $0.pathExtension == "app" }
                        .filter { seen.insert($0.lastPathComponent).inserted }.map(app)
                    guard !apps.isEmpty else { continue }
                    let name = fileManager.displayName(atPath: entry.path)
                    if var folder = folders[name] {
                        folder.children += apps
                        folders[name] = folder
                    } else {
                        folders[name] = UkishimaLauncherItem(url: entry, name: name, children: apps)
                    }
                }
            }
        }
        let sortedFolders = folders.values.map { folder -> UkishimaLauncherItem in
            var copy = folder
            copy.children.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return copy
        }
        return (items + sortedFolders).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func allApps(_ items: [UkishimaLauncherItem]) -> [UkishimaLauncherItem] {
        items.flatMap { $0.isFolder ? $0.children : [$0] }
    }

    private static func app(_ url: URL) -> UkishimaLauncherItem {
        let name = FileManager.default.displayName(atPath: url.path)
        return UkishimaLauncherItem(url: url, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
    }

    private static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles])) ?? []
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}

/// Arithmetic for the search field, written out so no input can crash it:
/// + − × ÷, brackets, percent and German number format (1.027,60).
enum UkishimaCalculator {
    static func evaluate(_ input: String) -> Double? {
        let cleaned = input.replacingOccurrences(of: " ", with: "")
        guard cleaned.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/×÷:")) != nil,
              cleaned.allSatisfy({ "0123456789.,+-*/×÷:()%".contains($0) }) else { return nil }
        var parser = Parser(tokens: tokenize(cleaned))
        guard let value = parser.expression(), parser.atEnd, value.isFinite else { return nil }
        return value
    }

    static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 8
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private enum Token: Equatable { case number(Double), op(Character), open, close, percent }

    private static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var number = ""
        func flush() {
            guard !number.isEmpty else { return }
            // German: dots group thousands, a comma marks decimals.
            let normal = number.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            if let value = Double(normal) { tokens.append(.number(value)) } else { tokens.append(.op("?")) }
            number = ""
        }
        for character in text {
            if character.isNumber || character == "." || character == "," {
                number.append(character)
                continue
            }
            flush()
            switch character {
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "%": tokens.append(.percent)
            case "×": tokens.append(.op("*"))
            case "÷", ":": tokens.append(.op("/"))
            default: tokens.append(.op(character))
            }
        }
        flush()
        return tokens
    }

    private struct Parser {
        let tokens: [Token]
        var index = 0
        var atEnd: Bool { index == tokens.count }

        init(tokens: [Token]) { self.tokens = tokens }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while index < tokens.count, case .op(let op) = tokens[index], op == "+" || op == "-" {
                index += 1
                guard let right = term() else { return nil }
                value = op == "+" ? value + right : value - right
            }
            return value
        }

        mutating func term() -> Double? {
            guard var value = factor() else { return nil }
            while index < tokens.count, case .op(let op) = tokens[index], op == "*" || op == "/" {
                index += 1
                guard let right = factor() else { return nil }
                if op == "/" { guard right != 0 else { return nil } }
                value = op == "*" ? value * right : value / right
            }
            return value
        }

        mutating func factor() -> Double? {
            guard index < tokens.count else { return nil }
            var value: Double
            switch tokens[index] {
            case .op("-"):
                index += 1
                guard let inner = factor() else { return nil }
                return -inner
            case .number(let number):
                index += 1
                value = number
            case .open:
                index += 1
                guard let inner = expression(), index < tokens.count, tokens[index] == .close else { return nil }
                index += 1
                value = inner
            default:
                return nil
            }
            if index < tokens.count, tokens[index] == .percent {
                index += 1
                value /= 100
            }
            return value
        }
    }
}

/// A full-screen panel that takes the keyboard without bringing Ukishima
/// to the front.
final class UkishimaLauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class UkishimaLauncherController: NSObject, NSWindowDelegate {
    static let shared = UkishimaLauncherController()

    private var panel: UkishimaLauncherPanel?
    private let hotkey = QuickToolHotkey(id: 9101)
    /// ⌥ Space.
    static let shortcut = GlobalShortcut(keyCode: 49, modifiers: [.option])

    var isOpen: Bool { panel?.isVisible == true }

    func start() {
        hotkey.onPress = { MainActor.assumeIsolated { UkishimaLauncherController.shared.toggle() } }
        hotkey.sync(enabled: true, shortcut: Self.shortcut, storageKey: "ukishima.launcher.shortcut")
    }

    func toggle() { isOpen ? close() : open() }

    func open() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: UkishimaLauncherView(items: UkishimaLauncherCatalog.load()) {
            UkishimaLauncherController.shared.close()
        })
        panel.setFrame(screen.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    private func makePanel() -> UkishimaLauncherPanel {
        let panel = UkishimaLauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                          backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        return panel
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Launcher", action: #selector(menuOpen), keyEquivalent: " ")
        item.keyEquivalentModifierMask = [.option]
        item.target = self
        return item
    }

    @objc private func menuOpen() { open() }
}
