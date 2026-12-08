// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import AppKit
import SwiftUI
import WebKit

/// The island's Widgets page: installed web widgets side by side, each in
/// its own sealed web view.
struct NotchWidgetsView: View {
    let size: CGSize
    @ObservedObject private var store = UkishimaWidgetStore.shared

    private static let spacing: CGFloat = 8

    var body: some View {
        Group {
            if store.widgets.isEmpty {
                NotchEmptyView(symbol: NotchModule.widgets.symbol, message: emptyMessage) {
                    NotchPillButton(title: "Widget-Ordner öffnen", prominent: true) { store.openFolder() }
                }
            } else {
                let height = cardHeight
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.spacing) {
                        ForEach(store.widgets) { widget in
                            card(widget, height: height)
                        }
                    }
                    .frame(minWidth: size.width, minHeight: size.height)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { store.reload() }
    }

    private var emptyMessage: String {
        if let problem = store.problems.first { return problem }
        return "Noch keine Widgets installiert. Öffne eine .jbwidget-Datei per Doppelklick oder kopiere einen Widget-Ordner hierher."
    }

    /// One height for every card, so they share a line and all fit side by
    /// side. Only when even the minimum does not fit does the row scroll.
    private var cardHeight: CGFloat {
        let widths = store.widgets.reduce(CGFloat(0)) { $0 + $1.manifest.size.aspect }
        let gaps = Self.spacing * CGFloat(max(0, store.widgets.count - 1))
        let fitting = (size.width - gaps) / max(1, widths)
        return max(40, min(size.height, fitting))
    }

    private func card(_ widget: UkishimaWidget, height: CGFloat) -> some View {
        UkishimaWidgetWebView(widget: widget)
            .id("\(widget.id)|\(widget.manifest.version ?? "")|\(store.settingsRevision)")
            .frame(width: height * widget.manifest.size.aspect, height: height)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityLabel(widget.manifest.name)
    }
}

/// One widget: its folder is the only thing it may read, the network is
/// closed except for the hosts in its manifest, and nothing is stored
/// between launches except through host.storage.
struct UkishimaWidgetWebView: NSViewRepresentable {
    let widget: UkishimaWidget

    func makeCoordinator() -> Coordinator {
        Coordinator(widget: widget)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: UkishimaWidgetBridge.shim,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(context.coordinator.bridge, name: UkishimaWidgetBridge.handlerName)
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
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

    func updateNSView(_ nsView: WKWebView, context: Context) {}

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
