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
    /// In the settings: every tile can be dragged to a new place, removed
    /// with its minus and switched between small and large.
    var editing = false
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

    /// The row's width at the height it was last drawn at, measured.
    @State private var measured: (width: CGFloat, height: CGFloat)?

    /// Below this share of the island's height the row stops shrinking and
    /// scrolls instead, so text and dials stay readable.
    private static let smallestShare: CGFloat = 0.55

    /// The height at which the whole row fits the island's width. Every item
    /// grows with the height, so the row's width is the spacing plus a share
    /// of the height, and one measurement tells the height that fits.
    private var fittedHeight: CGFloat {
        let tallest = min(UkishimaNotchOverview.designHeight, size.height)
        let gaps = Self.spacing * CGFloat(max(0, visible.count - 1))
        guard let measured, measured.height > 0, measured.width > gaps else { return tallest.rounded(.down) }
        let perPoint = (measured.width - gaps) / measured.height
        let fitting = (size.width - gaps) / perPoint
        return max(tallest * Self.smallestShare, min(tallest, fitting)).rounded(.down)
    }

    var body: some View {
        let height = fittedHeight
        let scale = height / UkishimaNotchOverview.designHeight
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(columns, id: \.self) { column in
                    if column.count == 1, overview.size(of: column[0]) == .large {
                        tile(column[0], height: height, scale: scale)
                    } else {
                        // Two rows: small items stack, a single one sits in the top row.
                        let half = ((height - Self.spacing) / 2).rounded(.down)
                        VStack(alignment: .leading, spacing: Self.spacing) {
                            ForEach(column, id: \.self) { tile($0, height: half, scale: half / UkishimaNotchOverview.designHeight) }
                        }
                        .frame(height: height, alignment: .top)
                    }
                }
            }
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { remember(proxy.size.width, at: height) }
                    .onChange(of: proxy.size.width) { _, width in remember(width, at: height) }
            })
            .modifier(UkishimaOverviewEndDrop(active: editing))
            // Fits: centred in the island. Too wide even at the smallest height: scrolls from the left.
            .frame(minWidth: size.width, minHeight: size.height, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { store.reload() }
        .onChange(of: visible) { _, _ in measured = nil }
        .onChange(of: overview.sizes) { _, _ in measured = nil }
        .onChange(of: size) { _, _ in measured = nil }
    }

    /// The grid's columns: a large item alone, small items in pairs.
    private var columns: [[String]] {
        var result: [[String]] = []
        for id in visible {
            if overview.size(of: id) == .small, let last = result.last, last.count == 1,
               overview.size(of: last[0]) == .small {
                result[result.count - 1].append(id)
            } else {
                result.append([id])
            }
        }
        return result
    }

    @ViewBuilder private func tile(_ id: String, height: CGFloat, scale: CGFloat) -> some View {
        let shaped = cell(id, height: height, scale: scale)
            .clipShape(RoundedRectangle(cornerRadius: UkishimaCardStyle.radius * (height < 100 ? 0.75 : 1),
                                        style: .continuous))
        if editing {
            UkishimaOverviewEditTile(id: id) { shaped }
        } else {
            shaped
        }
    }

    private func remember(_ width: CGFloat, at height: CGFloat) {
        guard width > 0 else { return }
        if let measured, abs(measured.width - width) < 1, abs(measured.height - height) < 1 { return }
        measured = (width, height)
    }

    @ViewBuilder private func cell(_ id: String, height: CGFloat, scale: CGFloat) -> some View {
        if let card = UkishimaNotchOverview.card(id) {
            cardView(id)
                .frame(width: (card.width * scale).rounded(), height: height)
        } else if id.hasPrefix("web."), let widget = store.widgets.first(where: { "web.\($0.id)" == id && !$0.manifest.isBlueprint }) {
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

/// Dropped beside the tiles in the editor: to the end of the row. Only in
/// the editor, so the island keeps taking files dragged onto it.
private struct UkishimaOverviewEndDrop: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first else { return false }
                withAnimation(.easeOut(duration: 0.2)) { UkishimaNotchOverview.shared.move(id, before: nil) }
                return true
            }
        } else {
            content
        }
    }
}

/// A tile in the settings' editor: dragged by a cover that keeps clicks
/// away from the live widget under it, with a minus to remove it and a
/// button that switches it between small and large.
private struct UkishimaOverviewEditTile<Content: View>: View {
    let id: String
    @ViewBuilder let content: Content
    @ObservedObject private var overview = UkishimaNotchOverview.shared
    @State private var targeted = false

    var body: some View {
        let small = overview.size(of: id) == .small
        content
            .overlay {
                Color.black.opacity(targeted ? 0.35 : 0.001)
                    .contentShape(Rectangle())
                    .draggable(id) {
                        Text(UkishimaNotchOverview.title(id))
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(.black.opacity(0.8)))
                            .foregroundStyle(.white)
                    }
                    .dropDestination(for: String.self) { ids, _ in
                        guard let dragged = ids.first, dragged != id else { return false }
                        withAnimation(.easeOut(duration: 0.2)) { overview.move(dragged, before: id) }
                        return true
                    } isTargeted: { targeted = $0 }
            }
            .overlay(alignment: .topLeading) {
                badge("minus", help: "Aus der Übersicht entfernen") {
                    withAnimation(.easeOut(duration: 0.2)) { overview.remove(id) }
                }
            }
            .overlay(alignment: .topTrailing) {
                badge(small ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                      help: small ? "Groß machen" : "Klein machen") {
                    withAnimation(.easeOut(duration: 0.2)) { overview.toggleSize(of: id) }
                }
            }
            .contextMenu {
                Button(small ? "Groß" : "Klein") { overview.toggleSize(of: id) }
                Button("Entfernen", role: .destructive) { overview.remove(id) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(UkishimaNotchOverview.title(id))
    }

    private func badge(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .padding(5)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// One widget: its folder is the only thing it may read, the network is
/// closed except for the hosts in its manifest, and nothing is stored
/// between launches except through host.storage.
/// A web view whose right-click menu the host can replace.
final class UkishimaWidgetWKWebView: WKWebView {
    var menuItems: (@MainActor () -> [NSMenuItem])?

    /// The dock and the notch never become the key window, so the first click has to count.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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
    /// An app in its own window: it scrolls, draws its own background and may select text.
    var isApp = false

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
        controller.addUserScript(WKUserScript(source: isApp ? UkishimaWidgetBridge.appShim : UkishimaWidgetBridge.shim,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if !isApp {
            controller.addUserScript(WKUserScript(source: Self.noScrolling,
                                                  injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        controller.add(context.coordinator.bridge, name: UkishimaWidgetBridge.handlerName)
        configuration.userContentController = controller

        let webView = UkishimaWidgetWKWebView(frame: .zero, configuration: configuration)
        webView.menuItems = menuItems
        if !isApp { webView.setValue(false, forKey: "drawsBackground") }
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
