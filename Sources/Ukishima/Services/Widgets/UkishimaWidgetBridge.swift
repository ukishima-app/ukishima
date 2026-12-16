// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import Foundation
import WebKit

/// The `window.host` API inside a widget. Every call goes through here and is
/// checked against the permissions in the widget's manifest.
@MainActor
final class UkishimaWidgetBridge: NSObject, WKScriptMessageHandler {
    nonisolated static let handlerName = "ukishima"

    /// Injected before a widget's own scripts run: dark, transparent, no text selection.
    static let shim = makeShim(css: ":root{color-scheme:dark}html,body{margin:0;background:transparent;color:#fff;font:13px -apple-system,system-ui,sans-serif;-webkit-user-select:none;cursor:default}")

    /// For apps in their own window: light or dark like the Mac, everything else up to the app.
    static let appShim = makeShim(css: ":root{color-scheme:light dark}html,body{margin:0;font:13px -apple-system,system-ui,sans-serif}")

    nonisolated private static func makeShim(css: String) -> String {
        """
    (() => {
      let seq = 0;
      const pending = new Map();
      Object.defineProperty(window, '__ukishimaReply', { value: (id, ok, value) => {
        const p = pending.get(id);
        if (!p) return;
        pending.delete(id);
        ok ? p.resolve(value) : p.reject(new Error(value));
      }});
      const call = (method, args) => new Promise((resolve, reject) => {
        const id = ++seq;
        pending.set(id, { resolve, reject });
        window.webkit.messageHandlers.\(handlerName).postMessage({ id, method, args: args || {} });
      });
      window.host = Object.freeze({
        widget: Object.freeze({ info: () => call('widget.info') }),
        storage: Object.freeze({
          get: (key) => call('storage.get', { key }),
          set: (key, value) => call('storage.set', { key, value })
        }),
        settings: Object.freeze({
          get: (key) => call('settings.get', { key }),
          all: () => call('settings.all')
        }),
        media: Object.freeze({ nowPlaying: () => call('media.nowPlaying') }),
        system: Object.freeze({ info: () => call('system.info') }),
        app: Object.freeze({ open: () => call('app.open'), close: () => call('app.close') })
      });
      const style = document.createElement('style');
      style.textContent = '\(css)';
      document.documentElement.appendChild(style);
    })();
    """
    }

    let widget: UkishimaWidget
    weak var webView: WKWebView?

    init(widget: UkishimaWidget) {
        self.widget = widget
    }

    private static var storage: UserDefaults { UkishimaWidgetStore.defaults }

    /// Whose settings and storage this page uses: an app's mini widget uses the app's.
    private var owner: UkishimaWidget {
        guard let appID = widget.appID,
              let app = UkishimaWidgetStore.shared.apps.first(where: { $0.id == appID }) else { return widget }
        return app
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let id = body["id"] as? Int,
              let method = body["method"] as? String else { return }
        let args = body["args"] as? [String: Any] ?? [:]
        switch method {
        case "widget.info":
            reply(id, value: ["id": widget.id, "name": widget.manifest.name,
                              "version": Self.orNull(widget.manifest.version),
                              "size": widget.manifest.size.rawValue] as [String: Any])
        case "storage.get":
            guard let key = args["key"] as? String else { return fail(id, "Schlüssel fehlt") }
            let stored = Self.storage.string(forKey: storageKey(key))
            let value = stored.flatMap { $0.data(using: .utf8) }
                .flatMap { try? JSONSerialization.jsonObject(with: $0, options: [.fragmentsAllowed]) }
            reply(id, value: value ?? NSNull())
        case "storage.set":
            guard let key = args["key"] as? String else { return fail(id, "Schlüssel fehlt") }
            let value = args["value"] ?? NSNull()
            guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
                  data.count <= (widget.manifest.isApp ? 1024 : 64) * 1024,
                  let text = String(data: data, encoding: .utf8) else {
                return fail(id, "Wert ist zu groß oder nicht speicherbar")
            }
            Self.storage.set(text, forKey: storageKey(key))
            reply(id, value: NSNull())
        case "settings.get":
            guard let key = args["key"] as? String else { return fail(id, "Schlüssel fehlt") }
            let owner = owner
            guard let setting = owner.manifest.settings?.first(where: { $0.key == key }) else {
                return fail(id, "Einstellung \"\(key)\" steht nicht im Manifest")
            }
            reply(id, value: UkishimaWidgetStore.shared.value(of: setting, for: owner).json)
        case "settings.all":
            let owner = owner
            var values: [String: Any] = [:]
            for setting in owner.manifest.settings ?? [] {
                values[setting.key] = UkishimaWidgetStore.shared.value(of: setting, for: owner).json
            }
            reply(id, value: values)
        case "app.open":
            guard widget.appID != nil, owner.manifest.isApp else { return fail(id, "Nur das Mini-Widget einer App kann sie öffnen") }
            UkishimaWebAppWindows.shared.toggleOverlay(owner, from: webView?.window)
            reply(id, value: NSNull())
        case "app.close":
            if widget.manifest.isApp { UkishimaWebAppWindows.shared.close(id: widget.id) }
            reply(id, value: NSNull())
        case "media.nowPlaying":
            guard widget.manifest.allows("media") else { return fail(id, "Recht \"media\" fehlt im Manifest") }
            reply(id, value: Self.nowPlaying())
        case "system.info":
            guard widget.manifest.allows("system") else { return fail(id, "Recht \"system\" fehlt im Manifest") }
            reply(id, value: Self.systemInfo())
        default:
            fail(id, "Unbekannte Methode \(method)")
        }
    }

    /// JSON needs NSNull where Swift has nil.
    private static func orNull<T>(_ value: T?) -> Any {
        value.map { $0 as Any } ?? NSNull()
    }

    private func storageKey(_ key: String) -> String {
        "\(widget.appID ?? widget.id).\(key)"
    }

    private static func nowPlaying() -> Any {
        guard let playback = NotchMusicService.shared.playback else { return NSNull() }
        return [
            "title": orNull(playback.track.title),
            "artist": orNull(playback.track.artist),
            "album": orNull(playback.track.album),
            "isPlaying": playback.isPlaying,
            "elapsed": playback.elapsed,
            "duration": playback.duration,
        ] as [String: Any]
    }

    private static func systemInfo() -> Any {
        let snapshot = SystemMonitor.shared.snapshot
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "nominal"
        case .fair: thermal = "fair"
        case .serious: thermal = "serious"
        case .critical: thermal = "critical"
        @unknown default: thermal = "unknown"
        }
        return [
            "cpu": orNull(snapshot.cpuUsage),
            "memoryUsed": orNull(snapshot.memoryUsed.map { Double($0) }),
            "memoryTotal": orNull(snapshot.memoryTotal.map { Double($0) }),
            "thermal": thermal,
        ] as [String: Any]
    }

    private func reply(_ id: Int, value: Any) {
        send(id, ok: true, value: value)
    }

    private func fail(_ id: Int, _ message: String) {
        send(id, ok: false, value: message)
    }

    private func send(_ id: Int, ok: Bool, value: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__ukishimaReply(\(id), \(ok), \(json))", completionHandler: nil)
    }

    /// Blocks all web traffic except the hosts the manifest names.
    static func compileRules(for widget: UkishimaWidget, completion: @escaping (WKContentRuleList?) -> Void) {
        var rules: [[String: Any]] = [
            ["trigger": ["url-filter": "^https?://"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^wss?://"], "action": ["type": "block"]],
        ]
        for host in widget.manifest.networkHosts where !host.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: host)
            rules.append(["trigger": ["url-filter": "^https://\(escaped)[:/]"], "action": ["type": "ignore-previous-rules"]])
            rules.append(["trigger": ["url-filter": "^wss://\(escaped)[:/]"], "action": ["type": "ignore-previous-rules"]])
        }
        let defaultStore: WKContentRuleListStore? = WKContentRuleListStore.default()
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8),
              let store = defaultStore else {
            completion(nil)
            return
        }
        let identifier = "ukishima.widget." + widget.id.replacingOccurrences(of: "/", with: "_")
        store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, _ in
            DispatchQueue.main.async { completion(list) }
        }
    }
}
