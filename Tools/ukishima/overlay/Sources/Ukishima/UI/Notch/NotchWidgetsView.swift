// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI
import WebKit

/// The island's overview page: cards and widgets side by side at one height,
/// in the order chosen in the settings. Ukishima's cards keep the widths of
/// the design; dock widgets and web widgets bring their own.
struct NotchWidgetsView: View {
    let size: CGSize
    @ObservedObject private var overview = UkishimaNotchOverview.shared
    @ObservedObject private var store = UkishimaWidgetStore.shared
    @ObservedObject private var settings = UkishimaDockSettings.shared

    private static let spacing: CGFloat = 10

    /// Web widgets that were removed in Ichiba drop out on their own.
    private var visible: [String] {
        overview.items.filter { id in
            !id.hasPrefix("web.") || store.widgets.contains { "web.\($0.id)" == id }
        }
    }

    var body: some View {
        let height = min(UkishimaNotchOverview.designHeight, size.height).rounded(.down)
        let scale = height / UkishimaNotchOverview.designHeight
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Self.spacing) {
                ForEach(Array(visible.enumerated()), id: \.element) { item in
                    cell(item.element, height: height, scale: scale)
                        .clipShape(RoundedRectangle(cornerRadius: UkishimaCardStyle.radius, style: .continuous))
                }
            }
            .frame(minWidth: size.width, minHeight: size.height, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { store.reload() }
    }

    @ViewBuilder private func cell(_ id: String, height: CGFloat, scale: CGFloat) -> some View {
        if let card = UkishimaNotchOverview.card(id) {
            cardView(id)
                .frame(width: (card.width * scale).rounded(), height: height)
        } else if id.hasPrefix("web."), let widget = store.widgets.first(where: { "web.\($0.id)" == id }) {
            UkishimaWidgetWebView(widget: widget)
                .id("\(widget.id)|\(widget.manifest.version ?? "")|\(store.settingsRevision)")
                .background(UkishimaCardStyle.fill)
                .accessibilityLabel(widget.manifest.name)
                .frame(width: (height * widget.manifest.size.aspect).rounded(), height: height)
        } else {
            // A dock widget, drawn as in the dock with the card height as its icon size.
            UkishimaDockWidgetView(id: id, vertical: false, width: settings.width(of: id, on: nil))
                .environment(\.dockIcon, height)
                .fixedSize()
                .frame(height: height)
        }
    }

    @ViewBuilder private func cardView(_ id: String) -> some View {
        switch id {
        case "card.music": UkishimaMusicCard()
        case "card.weather": UkishimaWeatherCard()
        case "card.month": UkishimaMonthCard()
        default: UkishimaAgendaCard()
        }
    }
}

/// One widget: its folder is the only thing it may read, the network is
/// closed except for the hosts in its manifest, and nothing is stored
/// between launches except through host.storage.
/// A web view whose right-click menu the host can replace.
final class UkishimaWidgetWKWebView: WKWebView {
    var menuItems: (@MainActor () -> [NSMenuItem])?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        if let menuItems {
            menu.removeAllItems()
            menuItems().forEach(menu.addItem)
        }
        super.willOpenMenu(menu, with: event)
    }
}

/// A menu item that runs a closure.
final class UkishimaClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, checked: Bool = false, enabled: Bool = true, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: enabled ? #selector(run) : nil, keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func run() { MainActor.assumeIsolated { handler() } }
}

struct UkishimaWidgetWebView: NSViewRepresentable {
    let widget: UkishimaWidget
    /// Scales the whole page; below 1 a widget fits a smaller place.
    var zoom: CGFloat = 1
    /// Replaces the web view's own right-click menu when set.
    var menuItems: (@MainActor () -> [NSMenuItem])? = nil

    /// A widget never scrolls: what does not fit stays hidden, without a scroll bar.
    private static let noScrolling = """
        (function () {
          var style = document.createElement('style');
          style.textContent = 'html, body { overflow: hidden !important; }';
          (document.head || document.documentElement).appendChild(style);
        })();
        """

    func makeCoordinator() -> Coordinator {
        Coordinator(widget: widget)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: UkishimaWidgetBridge.shim,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: Self.noScrolling,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.add(context.coordinator.bridge, name: UkishimaWidgetBridge.handlerName)
        configuration.userContentController = controller

        let webView = UkishimaWidgetWKWebView(frame: .zero, configuration: configuration)
        webView.menuItems = menuItems
        webView.setValue(false, forKey: "drawsBackground")
        webView.pageZoom = zoom
        webView.navigationDelegate = context.coordinator
        context.coordinator.bridge.webView = webView

        let widget = widget
        UkishimaWidgetBridge.compileRules(for: widget) { [weak webView] rules in
            guard let webView else { return }
            guard let rules else {
                // Without the network block the widget does not run at all.
                webView.loadHTMLString("<p style=\"padding:12px\">Widget konnte nicht sicher geladen werden.</p>",
                                       baseURL: nil)
                return
            }
            webView.configuration.userContentController.add(rules)
            webView.loadFileURL(widget.entryURL, allowingReadAccessTo: widget.folder)
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        if nsView.pageZoom != zoom { nsView.pageZoom = zoom }
        (nsView as? UkishimaWidgetWKWebView)?.menuItems = menuItems
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: UkishimaWidgetBridge.handlerName)
        nsView.navigationDelegate = nil
        nsView.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let widget: UkishimaWidget
        let bridge: UkishimaWidgetBridge

        init(widget: UkishimaWidget) {
            self.widget = widget
            self.bridge = UkishimaWidgetBridge(widget: widget)
        }

        /// The widget stays on its own page. A clicked web link opens in the
        /// default browser instead.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
            if url.isFileURL {
                let path = url.standardizedFileURL.path
                decisionHandler(path.hasPrefix(widget.folder.path + "/") ? .allow : .cancel)
                return
            }
            if url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated, url.scheme == "https" {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}
