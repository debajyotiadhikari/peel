import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Premium procedural macOS AppIcon.icns generator for Peel v2.0.
// Renders a sculpted satin-titanium Liquid Glass squircle featuring Peel's iconic
// rounded hollow-donut wheel with ONE luminous Solar Tangerine petal lifting away ("peeling").

let args = CommandLine.arguments
let outputICNS = args.count > 1 ? args[1] : "build/AppIcon.icns"
let previewPNG = args.count > 2 ? args[2] : nil
let outURL = URL(fileURLWithPath: outputICNS)
let iconsetURL = outURL.deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func roundedPetalPath(
    center: CGPoint,
    innerR: CGFloat,
    outerR: CGFloat,
    startRad: CGFloat,
    endRad: CGFloat,
    gap: CGFloat,
    outerCorner: CGFloat,
    innerCorner: CGFloat
) -> CGPath {
    let span = abs(startRad - endRad)
    let innerTrim = min(span * 0.28, asin(min(0.45, gap / max(1, 2.0 * innerR))))
    let outerTrim = min(span * 0.28, asin(min(0.45, gap / max(1, 2.0 * outerR))))

    let aOS = startRad - outerTrim
    let aOE = endRad + outerTrim
    let aIS = startRad - innerTrim
    let aIE = endRad + innerTrim

    let radialLen = max(4, outerR - innerR)
    let rOut = min(outerCorner, radialLen * 0.36, max(2, outerR * abs(aOS - aOE) * 0.36))
    let rIn  = min(innerCorner, radialLen * 0.34, max(2, innerR * abs(aIS - aIE) * 0.34))

    let dOut = rOut / max(1, outerR)
    let dIn  = rIn / max(1, innerR)

    let pt: (CGFloat, CGFloat) -> CGPoint = { r, a in
        CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
    }

    let path = CGMutablePath()
    path.move(to: pt(outerR - rOut, aOS))
    path.addQuadCurve(to: pt(outerR, aOS - dOut), control: pt(outerR, aOS))
    if aOS - dOut > aOE + dOut {
        path.addArc(center: center, radius: outerR, startAngle: aOS - dOut, endAngle: aOE + dOut, clockwise: true)
    }
    path.addQuadCurve(to: pt(outerR - rOut, aOE), control: pt(outerR, aOE))
    path.addLine(to: pt(innerR + rIn, aIE))
    path.addQuadCurve(to: pt(innerR, aIE + dIn), control: pt(innerR, aIE))
    if aIE + dIn < aIS - dIn {
        path.addArc(center: center, radius: innerR, startAngle: aIE + dIn, endAngle: aIS - dIn, clockwise: false)
    }
    path.addQuadCurve(to: pt(innerR + rIn, aIS), control: pt(innerR, aIS))
    path.closeSubpath()
    return path
}

func renderIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Standard Apple macOS HIG squircle safe margin
    let pad = s * 0.092
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cr = rect.width * 0.2237
    let squircle = CGPath(roundedRect: rect, cornerWidth: cr, cornerHeight: cr, transform: nil)
    let center = CGPoint(x: s * 0.5, y: s * 0.5)

    // 1. Grounded Apple-style ambient drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.022),
        blur: s * 0.044,
        color: CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.42)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.09, green: 0.09, blue: 0.12, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip inside squircle body — satin anodized graphite titanium base
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let baseCols = [
        CGColor(red: 0.18, green: 0.19, blue: 0.23, alpha: 1),
        CGColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1),
        CGColor(red: 0.06, green: 0.06, blue: 0.085, alpha: 1),
    ] as CFArray
    if let bg = CGGradient(colorsSpace: cs, colors: baseCols, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            bg,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Soft warm citrus caustic bounce emanating behind the lifted hero petal
    let heroCenter = CGPoint(x: center.x + s * 0.09, y: center.y + s * 0.10)
    let glowCols = [
        CGColor(red: 1.0, green: 0.42, blue: 0.10, alpha: 0.42),
        CGColor(red: 1.0, green: 0.36, blue: 0.08, alpha: 0.14),
        CGColor(red: 1.0, green: 0.36, blue: 0.08, alpha: 0.0),
    ] as CFArray
    if let glow = CGGradient(colorsSpace: cs, colors: glowCols, locations: [0.0, 0.48, 1.0]) {
        ctx.drawRadialGradient(glow, startCenter: heroCenter, startRadius: 0, endCenter: heroCenter, endRadius: s * 0.40, options: [])
    }

    // Subtle cool rim-light pool bottom-left for balanced studio lighting
    let coolCenter = CGPoint(x: rect.minX + rect.width * 0.22, y: rect.minY + rect.height * 0.20)
    let coolCols = [
        CGColor(red: 0.55, green: 0.65, blue: 0.85, alpha: 0.12),
        CGColor(red: 0.55, green: 0.65, blue: 0.85, alpha: 0.0),
    ] as CFArray
    if let cg = CGGradient(colorsSpace: cs, colors: coolCols, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(cg, startCenter: coolCenter, startRadius: 0, endCenter: coolCenter, endRadius: s * 0.36, options: [])
    }

    // 3. Draw 6 iconic rounded hollow-donut Liquid Glass petals
    //    5 frosted smoked-crystal petals + 1 luminous Solar Tangerine petal peeling outward!
    let count = 6
    let step = (CGFloat.pi * 2.0) / CGFloat(count)
    let startOffset = CGFloat.pi / 2.0 + step / 2.0
    let innerR = s * 0.128
    let outerR = s * 0.305
    let gap = s * 0.017
    let outCr = s * 0.028
    let inCr = s * 0.019

    // Pass A: 5 calm frosted glass petals (index 0, 2, 3, 4, 5)
    for i in 0..<count where i != 1 {
        let sRad = startOffset - CGFloat(i) * step
        let eRad = sRad - step
        let p = roundedPetalPath(
            center: center, innerR: innerR, outerR: outerR,
            startRad: sRad, endRad: eRad,
            gap: gap, outerCorner: outCr, innerCorner: inCr
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.012),
            blur: s * 0.026,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        )
        ctx.addPath(p)
        ctx.setFillColor(CGColor(red: 0.24, green: 0.26, blue: 0.32, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()
        // Subtle smoked pearl glass gradient
        let topA: CGFloat = (i == 0 || i == 5) ? 0.56 : 0.42
        let botA: CGFloat = (i == 0 || i == 5) ? 0.30 : 0.18
        let pCols = [
            CGColor(red: 0.88, green: 0.91, blue: 0.97, alpha: topA),
            CGColor(red: 0.38, green: 0.42, blue: 0.50, alpha: botA),
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: pCols, locations: [0, 1]) {
            ctx.drawLinearGradient(
                g,
                start: CGPoint(x: center.x - s * 0.12, y: center.y + outerR),
                end: CGPoint(x: center.x + s * 0.12, y: center.y - outerR),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        // Crisp inner glass bevel
        ctx.addPath(p)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.32))
        ctx.setLineWidth(max(0.8, s * 0.008))
        ctx.strokePath()
        ctx.restoreGState()

        ctx.addPath(p)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
        ctx.setLineWidth(max(0.6, s * 0.003))
        ctx.strokePath()
    }

    // Pass B: Hero petal #1 (1:30 position) — lifted outward slightly, glowing Solar Tangerine!
    let hs = startOffset - 1.0 * step
    let he = hs - step
    let hMid = (hs + he) / 2.0
    let liftDist = s * 0.036
    let hCenter = CGPoint(x: center.x + cos(hMid) * liftDist, y: center.y + sin(hMid) * liftDist)
    let heroPetal = roundedPetalPath(
        center: hCenter, innerR: innerR * 1.02, outerR: outerR * 1.03,
        startRad: hs, endRad: he,
        gap: gap * 0.92, outerCorner: outCr * 1.05, innerCorner: inCr * 1.05
    )

    // Warm radiant shadow cast underneath lifted hero petal
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: -s * 0.008, height: -s * 0.018),
        blur: s * 0.048,
        color: CGColor(red: 1.0, green: 0.36, blue: 0.04, alpha: 0.72)
    )
    ctx.addPath(heroPetal)
    ctx.setFillColor(CGColor(red: 1.0, green: 0.37, blue: 0.10, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Lush sculpted tangerine-to-amber liquid glass gradient
    ctx.saveGState()
    ctx.addPath(heroPetal)
    ctx.clip()
    let heroCols = [
        CGColor(red: 1.00, green: 0.76, blue: 0.24, alpha: 1),
        CGColor(red: 1.00, green: 0.48, blue: 0.10, alpha: 1),
        CGColor(red: 0.94, green: 0.26, blue: 0.06, alpha: 1),
    ] as CFArray
    if let hg = CGGradient(colorsSpace: cs, colors: heroCols, locations: [0.0, 0.48, 1.0]) {
        ctx.drawLinearGradient(
            hg,
            start: CGPoint(x: hCenter.x - s * 0.05, y: hCenter.y + outerR),
            end: CGPoint(x: hCenter.x + s * 0.24, y: hCenter.y + s * 0.02),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    // Glossy top-edge specular ribbon across hero petal
    let glossCols = [
        CGColor(red: 1.0, green: 0.96, blue: 0.85, alpha: 0.44),
        CGColor(red: 1.0, green: 0.96, blue: 0.85, alpha: 0.0),
    ] as CFArray
    if let gg = CGGradient(colorsSpace: cs, colors: glossCols, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            gg,
            startCenter: CGPoint(x: hCenter.x + s * 0.10, y: hCenter.y + s * 0.26),
            startRadius: 0,
            endCenter: CGPoint(x: hCenter.x + s * 0.10, y: hCenter.y + s * 0.26),
            endRadius: s * 0.22,
            options: []
        )
    }
    ctx.addPath(heroPetal)
    ctx.setStrokeColor(CGColor(red: 1, green: 0.95, blue: 0.85, alpha: 0.62))
    ctx.setLineWidth(max(1.0, s * 0.009))
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Crisp recessed hollow center pill ring (pure minimalist macOS precision)
    let hubR = s * 0.072
    let hubRect = CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: hubRect)
    ctx.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 0.92))
    ctx.fillPath()
    ctx.addEllipse(in: hubRect)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.20))
    ctx.setLineWidth(max(0.8, s * 0.005))
    ctx.strokePath()
    ctx.restoreGState()

    // 5. Outer anodized edge bevel + delicate upper glass sheen on squircle
    let sheenCols = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.11),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
    ] as CFArray
    if let sg = CGGradient(colorsSpace: cs, colors: sheenCols, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            sg,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.midY),
            options: []
        )
    }

    let rimRect = rect.insetBy(dx: s * 0.0025, dy: s * 0.0025)
    let rim = CGPath(roundedRect: rimRect, cornerWidth: cr, cornerHeight: cr, transform: nil)
    ctx.addPath(rim)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1.0, s * 0.006))
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()
}

func savePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "icon", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "icon", code: 2)
    }
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in sizes {
    guard let img = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try savePNG(img, to: iconsetURL.appendingPathComponent(filename))
    if px == 1024, let p = previewPNG {
        try savePNG(img, to: URL(fileURLWithPath: p))
    }
}

try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", outputICNS]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
try? FileManager.default.removeItem(at: iconsetURL)
print("Generated \(outputICNS)")
