// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import SwiftUI

// MARK: - Dot matrix

/// Digits from a grid of dots, five wide and seven high, like an old LED
/// display: lit dots in the colour, the others faintly visible.
struct DockMatrixText: View {
    let text: String
    let height: CGFloat
    let color: Color

    /// Each row of a glyph as five bits, left to right.
    private static let glyphs: [Character: [UInt8]] = [
        "0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "2": [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111],
        "3": [0b11111, 0b00010, 0b00100, 0b00010, 0b00001, 0b10001, 0b01110],
        "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        "6": [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100],
    ]

    private var columns: Int {
        text.reduce(0) { $0 + ($1 == ":" ? 1 : 5) } + max(0, text.count - 1)
    }

    var body: some View {
        let pitch = height / 7
        Canvas { context, _ in
            var x: CGFloat = 0
            let dot = pitch * 0.74
            for character in text {
                if character == ":" {
                    for row in 0..<7 {
                        let lit = row == 2 || row == 4
                        let rect = CGRect(x: x + (pitch - dot) / 2, y: CGFloat(row) * pitch + (pitch - dot) / 2, width: dot, height: dot)
                        context.fill(Path(ellipseIn: rect), with: .color(lit ? color : color.opacity(0.1)))
                    }
                    x += pitch * 2
                    continue
                }
                let rows = Self.glyphs[character] ?? Array(repeating: 0, count: 7)
                for (row, bits) in rows.enumerated() {
                    for column in 0..<5 {
                        let lit = bits & (1 << (4 - column)) != 0
                        let rect = CGRect(x: x + CGFloat(column) * pitch + (pitch - dot) / 2,
                                          y: CGFloat(row) * pitch + (pitch - dot) / 2, width: dot, height: dot)
                        context.fill(Path(ellipseIn: rect), with: .color(lit ? color : color.opacity(0.1)))
                    }
                }
                x += pitch * 6
            }
        }
        .frame(width: CGFloat(columns) * pitch, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Seven segments

/// Digits from seven bars each, lit in a neon colour with a soft glow; the
/// unlit bars stay faintly visible, as on a real display.
struct DockSegmentText: View {
    let text: String
    let height: CGFloat
    let color: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Which of the bars a…g each digit lights: a top, b upper right, c lower
    /// right, d bottom, e lower left, f upper left, g middle.
    private static let segments: [Character: String] = [
        "0": "abcdef", "1": "bc", "2": "abdeg", "3": "abcdg", "4": "bcfg",
        "5": "acdfg", "6": "acdefg", "7": "abc", "8": "abcdefg", "9": "abcdfg",
    ]

    private var digitWidth: CGFloat { height * 0.52 }
    private var colonWidth: CGFloat { height * 0.22 }
    private var gap: CGFloat { height * 0.1 }

    private var totalWidth: CGFloat {
        text.reduce(0) { $0 + ($1 == ":" ? colonWidth : digitWidth) } + gap * CGFloat(max(0, text.count - 1))
    }

    var body: some View {
        ZStack {
            draw(lit: false)
            draw(lit: true)
                .shadow(color: reduceTransparency ? .clear : color.opacity(0.9), radius: height * 0.06)
                .shadow(color: reduceTransparency ? .clear : color.opacity(0.5), radius: height * 0.16)
        }
        .frame(width: totalWidth, height: height)
        .accessibilityHidden(true)
    }

    /// The unlit bars, or the lit ones: drawn apart so only the lit ones glow.
    private func draw(lit: Bool) -> some View {
        Canvas { context, _ in
            var x: CGFloat = 0
            let thick = height * 0.11
            for character in text {
                if character == ":" {
                    if lit {
                        for y in [height * 0.32, height * 0.68] {
                            let rect = CGRect(x: x + (colonWidth - thick) / 2, y: y - thick / 2, width: thick, height: thick)
                            context.fill(Path(roundedRect: rect, cornerRadius: thick * 0.3), with: .color(color))
                        }
                    }
                    x += colonWidth + gap
                    continue
                }
                let on = Self.segments[character] ?? ""
                for segment in "abcdefg" where on.contains(segment) == lit {
                    context.fill(bar(segment, x: x, thick: thick), with: .color(lit ? color : color.opacity(0.08)))
                }
                x += digitWidth + gap
            }
        }
        .frame(width: totalWidth, height: height)
    }

    /// One bar as a long hexagon, its ends pointed so neighbours meet cleanly.
    private func bar(_ segment: Character, x: CGFloat, thick: CGFloat) -> Path {
        let w = digitWidth, h = height, inset = thick * 0.15
        let half = thick / 2
        func horizontal(_ y: CGFloat) -> Path {
            var path = Path()
            let left = x + half + inset, right = x + w - half - inset
            path.move(to: CGPoint(x: left, y: y))
            path.addLine(to: CGPoint(x: left + half, y: y - half))
            path.addLine(to: CGPoint(x: right - half, y: y - half))
            path.addLine(to: CGPoint(x: right, y: y))
            path.addLine(to: CGPoint(x: right - half, y: y + half))
            path.addLine(to: CGPoint(x: left + half, y: y + half))
            path.closeSubpath()
            return path
        }
        func vertical(_ cx: CGFloat, _ top: CGFloat, _ bottom: CGFloat) -> Path {
            var path = Path()
            let upper = top + half + inset, lower = bottom - half - inset
            path.move(to: CGPoint(x: cx, y: upper))
            path.addLine(to: CGPoint(x: cx + half, y: upper + half))
            path.addLine(to: CGPoint(x: cx + half, y: lower - half))
            path.addLine(to: CGPoint(x: cx, y: lower))
            path.addLine(to: CGPoint(x: cx - half, y: lower - half))
            path.addLine(to: CGPoint(x: cx - half, y: upper + half))
            path.closeSubpath()
            return path
        }
        let left = x + half, right = x + w - half
        switch segment {
        case "a": return horizontal(half)
        case "g": return horizontal(h / 2)
        case "d": return horizontal(h - half)
        case "f": return vertical(left, half, h / 2)
        case "b": return vertical(right, half, h / 2)
        case "e": return vertical(left, h / 2, h - half)
        default: return vertical(right, h / 2, h - half)
        }
    }
}

// MARK: - Dials

/// The analog clock's faces: minimal ticks, modern with four numerals on a
/// dark face, or classic with all twelve numerals and minute marks.
struct DockClockDial: View {
    let style: String
    let size: CGFloat
    let light: Bool
    let face: Color
    let ink: Color

    var body: some View {
        ZStack {
            Circle().fill(face)
            switch style {
            case "classic":
                ForEach(0..<60, id: \.self) { tick in
                    Capsule().fill(ink.opacity(tick % 5 == 0 ? 0.85 : 0.3))
                        .frame(width: max(0.7, size * (tick % 5 == 0 ? 0.02 : 0.01)), height: size * (tick % 5 == 0 ? 0.06 : 0.03))
                        .offset(y: -size * 0.44)
                        .rotationEffect(.degrees(Double(tick) * 6))
                }
                numerals(Array(1...12), radius: 0.33, font: 0.12)
            case "modern":
                numerals([12, 3, 6, 9], radius: 0.36, font: 0.14)
                ForEach([1, 2, 4, 5, 7, 8, 10, 11], id: \.self) { hour in
                    Circle().fill(ink.opacity(0.45)).frame(width: size * 0.03)
                        .offset(y: -size * 0.38)
                        .rotationEffect(.degrees(Double(hour) * 30))
                }
            default:
                ForEach(0..<12, id: \.self) { tick in
                    Capsule().fill(ink.opacity(tick % 3 == 0 ? 0.8 : 0.35))
                        .frame(width: max(1, size * 0.025), height: size * (tick % 3 == 0 ? 0.08 : 0.05))
                        .offset(y: -size * 0.4)
                        .rotationEffect(.degrees(Double(tick) * 30))
                }
            }
        }
        .frame(width: size, height: size)
    }

    private func numerals(_ hours: [Int], radius: CGFloat, font: CGFloat) -> some View {
        ForEach(hours, id: \.self) { hour in
            let angle = Double(hour) * 30 * .pi / 180
            Text("\(hour)")
                .font(.system(size: size * font, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .offset(x: sin(angle) * size * radius, y: -cos(angle) * size * radius)
        }
    }
}
