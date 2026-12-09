// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import CoreGraphics
import Foundation
import QuartzCore

/// Ukishima's own companion: a small cat. It reuses everything the core
/// companion does (eyes, moods, blinks, hops, palette) and only swaps the
/// body for a cat head with ears, and adds a nose, inner ears and whiskers.
/// The core reaches it through four small hooks, so Vorssaint updates still
/// apply cleanly.
enum UkishimaCatMascot {
    /// The cat's name in the style picker.
    static var title: String { isGerman ? "Katze" : "Cat" }

    /// The eighth color: nearly black, lifted just enough to stand out
    /// from the black island, with amber eyes.
    static let nightLight = NotchMascotColor(red: 0.25, green: 0.25, blue: 0.28)
    static let nightShade = NotchMascotColor(red: 0.11, green: 0.11, blue: 0.13)
    static let nightEye = NotchMascotColor(red: 1.00, green: 0.78, blue: 0.28)
    static let nightLine = NotchMascotColor(red: 0.58, green: 0.58, blue: 0.62)

    static var nightTitle: String { isGerman ? "Nacht" : "Night" }

    private static var isGerman: Bool {
        let stored = UserDefaults.standard.string(forKey: "appLanguage")
        return (stored ?? Locale.preferredLanguages.first ?? "en").hasPrefix("de")
    }

    /// Where the eyes and the highlight sit on the cat's head.
    static let face = NotchMascotFaceLayout(leftEye: CGPoint(x: 0.36, y: 0.60), rightEye: CGPoint(x: 0.64, y: 0.60),
                                            eyeSize: CGSize(width: 0.09, height: 0.17),
                                            shineCenter: CGPoint(x: 0.29, y: 0.45), shineRadii: CGSize(width: 0.065, height: 0.04),
                                            shineAngle: -0.5)

    /// Head and ears in a square of `size` points, from its top left corner.
    static func head(size: CGFloat) -> CGPath {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * size, y: y * size) }
        var shape: CGPath = CGPath(ellipseIn: CGRect(x: 0.10 * size, y: 0.32 * size, width: 0.80 * size, height: 0.62 * size),
                                   transform: nil)
        // Each ear is merged in as a real union, so the outline has no seam
        // where an ear overlaps the head, whichever way its points run.
        for mirrored in [false, true] {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { point(mirrored ? 1 - x : x, y) }
            let ear = CGMutablePath()
            ear.move(to: p(0.13, 0.56))
            ear.addLine(to: p(0.15, 0.20))
            ear.addQuadCurve(to: p(0.24, 0.15), control: p(0.16, 0.10))
            ear.addLine(to: p(0.47, 0.36))
            ear.closeSubpath()
            shape = shape.union(ear)
        }
        return shape
    }

    /// The figure's box, for centring it on a line.
    static func bounds(size: CGFloat) -> CGRect { head(size: size).boundingBoxOfPath }

    /// How far below the middle of its box the cat's own middle sits.
    static var figureOffset: CGFloat { bounds(size: 1).midY - 0.5 }

    private static let layerName = "ukishimaCatDetails"

    /// Called from the core rig's configure(). Shows the cat's details and
    /// head when the cat is chosen, and hides them for every other style.
    static func dress(_ tilter: CALayer, above fill: CALayer, fillMask: CAShapeLayer, eyes: [CAShapeLayer],
                      look: NotchMascotLook, size: CGFloat, scale: CGFloat) {
        let night = look.palette == .night
        if night {
            // Ink eyes would vanish on a dark body, so every style glows amber.
            for eye in eyes {
                eye.fillColor = nightEye.cgColor
                eye.shadowColor = nightEye.cgColor
            }
        }
        let details: CALayer
        if let existing = tilter.sublayers?.first(where: { $0.name == layerName }) {
            details = existing
        } else {
            details = CALayer()
            details.name = layerName
            tilter.insertSublayer(details, above: fill)
        }
        details.actions = quiet
        guard look.style == .cat else {
            details.isHidden = true
            return
        }
        details.isHidden = false
        details.frame = CGRect(x: 0, y: 0, width: size, height: size)
        details.contentsScale = scale
        fillMask.path = head(size: size)

        let palette = look.palette
        let inner = shape(scale: scale)
        inner.path = innerEars(size: size)
        inner.fillColor = (night ? nightShade : palette.shade).cgColor
        inner.opacity = 0.75

        let nose = shape(scale: scale)
        nose.path = nosePath(size: size)
        nose.fillColor = (night ? nightLine : NotchMascotColor.ink).cgColor

        let whiskers = shape(scale: scale)
        whiskers.path = whiskerPath(size: size)
        whiskers.fillColor = nil
        whiskers.strokeColor = (night ? nightLine : palette.shade).cgColor
        whiskers.lineWidth = max(0.5, size * 0.025)
        whiskers.lineCap = .round

        details.sublayers = [inner, whiskers, nose]
        for layer in [inner, whiskers, nose] { layer.frame = details.bounds }
    }

    private static let quiet: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "path": NSNull(), "hidden": NSNull(),
        "sublayers": NSNull(), "frame": NSNull(), "opacity": NSNull(),
    ]

    private static func shape(scale: CGFloat) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.contentsScale = scale
        layer.actions = quiet
        return layer
    }

    private static func innerEars(size: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for mirrored in [false, true] {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (mirrored ? 1 - x : x) * size, y: y * size) }
            path.move(to: p(0.19, 0.44))
            path.addLine(to: p(0.205, 0.25))
            path.addLine(to: p(0.36, 0.37))
            path.closeSubpath()
        }
        return path
    }

    private static func nosePath(size: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let width = 0.075 * size, top = 0.70 * size, center = 0.5 * size
        path.move(to: CGPoint(x: center - width / 2, y: top))
        path.addLine(to: CGPoint(x: center + width / 2, y: top))
        path.addLine(to: CGPoint(x: center, y: top + width * 0.75))
        path.closeSubpath()
        return path
    }

    private static func whiskerPath(size: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for mirrored in [false, true] {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (mirrored ? 1 - x : x) * size, y: y * size) }
            path.move(to: p(0.25, 0.73))
            path.addLine(to: p(0.03, 0.69))
            path.move(to: p(0.25, 0.78))
            path.addLine(to: p(0.05, 0.83))
        }
        return path
    }
}
