import AppKit
import CoreGraphics
import Foundation

// MARK: - Peel v2.0 Design Tokens ("Liquid Citrus Glass")

enum PeelTokens {
    // Canvas & compact hollow-donut geometry (points)
    static let canvasWidth: CGFloat = 492
    static let canvasHeight: CGFloat = 496

    static let innerRadius: CGFloat = 54
    static let outerRadius: CGFloat = 132
    static let secondaryInnerRadius: CGFloat = 140
    static let secondaryOuterRadius: CGFloat = 192

    static let petalGapPoints: CGFloat = 4.6
    static let outerCornerRadius: CGFloat = 11.0
    static let innerCornerRadius: CGFloat = 8.0

    // Single-accent palette (Solar Tangerine — ONLY on hover / active / progress / pin)
    static let accentStart = NSColor(srgbRed: 1.00, green: 0.37, blue: 0.10, alpha: 1.0) // #FF5E1A
    static let accentEnd   = NSColor(srgbRed: 1.00, green: 0.56, blue: 0.04, alpha: 1.0) // #FF8F0A
    static let accentSolid = NSColor(srgbRed: 1.00, green: 0.39, blue: 0.10, alpha: 1.0)
    static let success     = NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0) // #30D158
    static let error       = NSColor(srgbRed: 1.00, green: 0.27, blue: 0.23, alpha: 1.0) // #FF453A

    // Frosted Glass palette
    static func petalFillTop(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 0.21, green: 0.22, blue: 0.27, alpha: 0.72)
            : NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 0.84)
    }

    static func petalFillBottom(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 0.68)
            : NSColor(srgbRed: 0.93, green: 0.95, blue: 0.97, alpha: 0.68)
    }

    static func petalBorder(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.19)
            : NSColor(srgbRed: 0.28, green: 0.32, blue: 0.36, alpha: 0.18)
    }

    static func petalInnerSpecular(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.24)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.86)
    }

    static func inkPrimary(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.94)
            : NSColor(srgbRed: 0.09, green: 0.10, blue: 0.12, alpha: 0.92)
    }

    static func inkSecondary(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.64)
            : NSColor(srgbRed: 0.20, green: 0.22, blue: 0.26, alpha: 0.66)
    }

    static func pillFill(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 0.11, green: 0.12, blue: 0.16, alpha: 0.78)
            : NSColor(srgbRed: 0.99, green: 0.99, blue: 1.00, alpha: 0.86)
    }

    static func pillBorder(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.20)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.90)
    }

    // SF Pro Rounded typography
    static func roundedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: desc, size: size) {
            return rounded
        }
        return base
    }

    static func monoDigits(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }
}

// MARK: - Precision Rounded Annular Petal Geometry (Parallel Gutters + Smooth Fillets)

enum PeelGeometry {
    /// Returns a C1-smooth rounded annular sector with parallel point-width gutters.
    static func roundedPetalPath(
        center: CGPoint,
        innerR: CGFloat,
        outerR: CGFloat,
        startRad: CGFloat,
        endRad: CGFloat,
        gapPoints: CGFloat = PeelTokens.petalGapPoints,
        outerCorner: CGFloat = PeelTokens.outerCornerRadius,
        innerCorner: CGFloat = PeelTokens.innerCornerRadius
    ) -> CGPath {
        // Parallel linear offset along radial edges -> constant gap from hub to rim!
        let span = abs(startRad - endRad)
        let innerTrim = min(span * 0.28, asin(min(0.45, gapPoints / max(1, 2.0 * innerR))))
        let outerTrim = min(span * 0.28, asin(min(0.45, gapPoints / max(1, 2.0 * outerR))))

        // Going clockwise from startRad -> endRad (startRad > endRad in AppKit math coords)
        let aOS = startRad - outerTrim
        let aOE = endRad + outerTrim
        let aIS = startRad - innerTrim
        let aIE = endRad + innerTrim

        let radialLen = max(4, outerR - innerR)
        let rOut = min(outerCorner, radialLen * 0.36, max(2, outerR * abs(aOS - aOE) * 0.36))
        let rIn  = min(innerCorner, radialLen * 0.34, max(2, innerR * abs(aIS - aIE) * 0.36))

        let dOut = rOut / max(1, outerR)
        let dIn  = rIn / max(1, innerR)

        // Exact edge-to-corner points
        let pt: (CGFloat, CGFloat) -> CGPoint = { r, a in
            CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
        }

        let pOutStartCorner = pt(outerR, aOS)
        let pOutStartArc    = pt(outerR, aOS - dOut)
        let pOutStartRad    = pt(outerR - rOut, aOS)

        let pOutEndCorner   = pt(outerR, aOE)
        let pOutEndRad      = pt(outerR - rOut, aOE)

        let pInEndCorner    = pt(innerR, aIE)
        let pInEndArc       = pt(innerR, aIE + dIn)
        let pInEndRad       = pt(innerR + rIn, aIE)

        let pInStartCorner  = pt(innerR, aIS)
        let pInStartRad     = pt(innerR + rIn, aIS)

        let path = CGMutablePath()
        path.move(to: pOutStartRad)
        path.addQuadCurve(to: pOutStartArc, control: pOutStartCorner)
        if aOS - dOut > aOE + dOut {
            path.addArc(center: center, radius: outerR, startAngle: aOS - dOut, endAngle: aOE + dOut, clockwise: true)
        }
        path.addQuadCurve(to: pOutEndRad, control: pOutEndCorner)
        path.addLine(to: pInEndRad)
        path.addQuadCurve(to: pInEndArc, control: pInEndCorner)
        if aIE + dIn < aIS - dIn {
            path.addArc(center: center, radius: innerR, startAngle: aIE + dIn, endAngle: aIS - dIn, clockwise: false)
        }
        path.addQuadCurve(to: pInStartRad, control: pInStartCorner)
        path.closeSubpath()
        return path
    }
}

// MARK: - Runtime-Safe Native Liquid Glass View (Compiles on macOS 15 CI SDK, Upgrades on macOS 26/27!)

enum PeelGlassFactory {
    /// Creates an `NSGlassEffectView` on macOS 26/27 at runtime without referencing the symbol at compile time,
    /// so GitHub's `macos-15` runner compiles cleanly with zero errors.
    static func makeGlassView(frame: NSRect, dark: Bool) -> NSView {
        if #available(macOS 26.0, *),
           let cls = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let v = cls.init(frame: frame)
            v.wantsLayer = true
            configure(view: v, dark: dark)
            return v
        }
        let v = NSVisualEffectView(frame: frame)
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        configure(view: v, dark: dark)
        return v
    }

    static func configure(view: NSView, dark: Bool) {
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if let vev = view as? NSVisualEffectView {
            vev.material = dark ? .hudWindow : .popover
            return
        }
        // Configure NSGlassEffectView dynamically via KVC (safe across macOS 26 & 27)
        if view.responds(to: NSSelectorFromString("setTintColor:")) {
            let tint = dark
                ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.13, alpha: 0.24)
                : NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 0.30)
            view.setValue(tint, forKey: "tintColor")
        }
        if view.responds(to: NSSelectorFromString("setStyle:")) {
            // 0 = regular, 1 = clear (safe fallback across SDK builds)
            view.setValue(dark ? 1 : 0, forKey: "style")
        }
        if #available(macOS 27.0, *), view.responds(to: NSSelectorFromString("setEffectIsInteractive:")) {
            view.setValue(true, forKey: "effectIsInteractive")
        }
    }

    static func setCornerRadius(_ radius: CGFloat, on view: NSView) {
        if view is NSVisualEffectView {
            view.layer?.cornerRadius = radius
            view.layer?.masksToBounds = true
            return
        }
        if view.responds(to: NSSelectorFromString("setCornerRadius:")) {
            view.setValue(radius, forKey: "cornerRadius")
        } else {
            view.layer?.cornerRadius = radius
        }
    }
}
