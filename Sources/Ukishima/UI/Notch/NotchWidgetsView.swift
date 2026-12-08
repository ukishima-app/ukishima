// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI
import WebKit

/// The island's overview page: the song that is playing, the installed web
/// widgets, the month and the next events, side by side at one height.
struct NotchWidgetsView: View {
    let size: CGSize
    @ObservedObject private var store = UkishimaWidgetStore.shared

    private static let spacing: CGFloat = 10

    private enum Item: Identifiable {
        case music, web(UkishimaWidget), month, agenda

        var id: String {
            switch self {
            case .music: return "music"
            case .web(let widget): return "web.\(widget.id)"
            case .month: return "month"
            case .agenda: return "agenda"
            }
        }

        var aspect: CGFloat {
            switch self {
            case .music: return 2.0
            case .web(let widget): return widget.manifest.size.aspect
            case .month: return 1.1
            case .agenda: return 1.55
            }
        }
    }

    private var items: [Item] {
        [.music] + store.widgets.map(Item.web) + [.month, .agenda]
    }

    var body: some View {
        let items = items
        let height = cardHeight(items)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Self.spacing) {
                ForEach(items) { item in
                    card(item, height: height)
                        .frame(width: (height * item.aspect).rounded(), height: height)
                        .clipShape(RoundedRectangle(cornerRadius: UkishimaCardStyle.radius, style: .continuous))
                }
            }
            .frame(minWidth: size.width, minHeight: size.height, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { store.reload() }
    }

    /// One height for every card, so they share a line and fit side by side.
    /// Only when even the minimum does not fit does the row scroll.
    private func cardHeight(_ items: [Item]) -> CGFloat {
        let widths = items.reduce(CGFloat(0)) { $0 + $1.aspect }
        let gaps = Self.spacing * CGFloat(max(0, items.count - 1))
        let fitting = (size.width - gaps) / max(1, widths)
        return max(96, min(size.height, fitting)).rounded(.down)
    }

    @ViewBuilder private func card(_ item: Item, height: CGFloat) -> some View {
        switch item {
        case .music: UkishimaMusicCard()
        case .month: UkishimaMonthCard()
        case .agenda: UkishimaAgendaCard()
        case .web(let widget):
            UkishimaWidgetWebView(widget: widget)
                .id("\(widget.id)|\(widget.manifest.version ?? "")|\(store.settingsRevision)")
                .background(UkishimaCardStyle.fill)
                .accessibilityLabel(widget.manifest.name)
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
