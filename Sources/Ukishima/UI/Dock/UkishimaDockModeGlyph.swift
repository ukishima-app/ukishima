// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

/// What a switch key in the dock shows: where it switches to.
enum UkishimaDockMode {
    case apps, widgets, toolbarShow, toolbarHide
}

/// A widget card: the one drawing without an SF Symbol, drawn at the weight
/// of the symbols beside it.
private struct UkishimaWidgetCardGlyph: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let line = w * 0.085
            let card = CGRect(x: line / 2, y: h * 0.18, width: w - line, height: h * 0.64)
            context.stroke(Path(roundedRect: card, cornerRadius: card.height * 0.24, style: .continuous),
                           with: .color(.white), lineWidth: line)
            let x = card.minX + card.width * 0.2
            var lines = Path()
            lines.move(to: CGPoint(x: x, y: card.minY + card.height * 0.38))
            lines.addLine(to: CGPoint(x: x + card.width * 0.38, y: card.minY + card.height * 0.38))
            lines.move(to: CGPoint(x: x, y: card.minY + card.height * 0.64))
            lines.addLine(to: CGPoint(x: x + card.width * 0.22, y: card.minY + card.height * 0.64))
            context.stroke(lines, with: .color(.white), style: StrokeStyle(lineWidth: line, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// A switch key, the same size, shape and symbol weight as every other key.
struct UkishimaDockModeTile: View {
    let mode: UkishimaDockMode
    @Environment(\.dockIcon) private var icon

    var body: some View {
        Group {
            switch mode {
            case .apps: symbol("square.grid.2x2")
            case .toolbarShow: symbol("keyboard")
            case .toolbarHide: symbol("keyboard.chevron.compact.down")
            case .widgets:
                UkishimaWidgetCardGlyph()
                    .foregroundStyle(DockMetrics.ink)
                    .colorMultiply(DockMetrics.ink)
                    .frame(width: icon * 0.46, height: icon * 0.46)
            }
        }
        .id(mode)
        .transition(.opacity.combined(with: .scale(scale: 0.8)))
        .frame(width: icon, height: icon)
        .background(RoundedRectangle(cornerRadius: icon * 0.25, style: .continuous).fill(DockMetrics.tile))
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: icon * 0.4, weight: .medium))
            .foregroundStyle(DockMetrics.ink)
    }
}
