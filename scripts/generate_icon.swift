import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Procedural macOS AppIcon.icns generator for Peel.
// Draws a sculpted "Optical Glass & Liquid Citrus" squircle emblem at all 10 HIG sizes
// and invokes `/usr/bin/iconutil` to package AppIcon.icns.

let args = CommandLine.arguments
let outputICNS = args.count > 1 ? args[1] : "build/AppIcon.icns"
let outURL = URL(fileURLWithPath: outputICNS)
let iconsetURL = outURL.deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS HIG icon canvas padding (safe inset ~9.5% on each side)
    let pad = s * 0.095
    let squircleRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cornerRadius = squircleRect.width * 0.224

    // Soft outer drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.022),
        blur: s * 0.048,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48)
    )
    let outerPath = CGPath(roundedRect: squircleRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(outerPath)
    ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle body
    ctx.saveGState()
    ctx.addPath(outerPath)
    ctx.clip()

    // Obsidian base gradient
    let bgColors = [
        CGColor(red: 0.16, green: 0.15, blue: 0.19, alpha: 1),
        CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1),
        CGColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1),
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: s * 0.5, y: squircleRect.maxY),
            end: CGPoint(x: s * 0.5, y: squircleRect.minY),
            options: []
        )
    }

    // Warm ambient citrus glow centered behind emblem
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let glowColors = [
        CGColor(red: 1.0, green: 0.50, blue: 0.08, alpha: 0.34),
        CGColor(red: 1.0, green: 0.32, blue: 0.12, alpha: 0.10),
        CGColor(red: 1.0, green: 0.32, blue: 0.12, alpha: 0.0),
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.48, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: center, startRadius: 0,
            endCenter: center, endRadius: s * 0.42,
            options: []
        )
    }

    // Subtle concentric optical glass ring behind segments
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
    ctx.setLineWidth(max(1, s * 0.006))
    ctx.addEllipse(in: CGRect(x: center.x - s * 0.30, y: center.y - s * 0.30, width: s * 0.60, height: s * 0.60))
    ctx.strokePath()
    ctx.restoreGState()

    // 3 Sculpted Citrus Peel Spiral Ribbons
    let ribbonSpecs: [(startDeg: CGFloat, endDeg: CGFloat, inner: CGFloat, outer: CGFloat, c1: [CGFloat], c2: [CGFloat])] = [
        (98, 206, 0.145, 0.285, [1.0, 0.78, 0.22, 1.0], [1.0, 0.48, 0.04, 1.0]),
        (218, 326, 0.145, 0.285, [1.0, 0.54, 0.08, 1.0], [1.0, 0.31, 0.20, 1.0]),
        (338, 446, 0.145, 0.285, [1.0, 0.42, 0.24, 1.0], [0.98, 0.68, 0.14, 1.0]),
    ]

    for spec in ribbonSpecs {
        let startRad = spec.startDeg * .pi / 180
        let endRad = spec.endDeg * .pi / 180
        let innerR = s * spec.inner
        let outerR = s * spec.outer

        let path = CGMutablePath()
        path.addArc(center: center, radius: outerR, startAngle: startRad, endAngle: endRad, clockwise: false)
        path.addArc(center: center, radius: innerR, startAngle: endRad, endAngle: startRad, clockwise: true)
        path.closeSubpath()

        // Cast warm shadow per segment
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.012),
            blur: s * 0.032,
            color: CGColor(red: 1.0, green: 0.38, blue: 0.04, alpha: 0.35)
        )
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: spec.c1[0], green: spec.c1[1], blue: spec.c1[2], alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        // Clip and paint glossy citrus gradient
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let cols = [
            CGColor(red: spec.c1[0], green: spec.c1[1], blue: spec.c1[2], alpha: spec.c1[3]),
            CGColor(red: spec.c2[0], green: spec.c2[1], blue: spec.c2[2], alpha: spec.c2[3]),
        ] as CFArray
        if let g = CGGradient(colorsSpace: colorSpace, colors: cols, locations: [0, 1]) {
            let p1 = CGPoint(x: center.x + cos(startRad) * outerR, y: center.y + sin(startRad) * outerR)
            let p2 = CGPoint(x: center.x + cos(endRad) * outerR, y: center.y + sin(endRad) * outerR)
            ctx.drawLinearGradient(g, start: p1, end: p2, options: [])
        }
        ctx.restoreGState()

        // Inner specular rim stroke
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.36))
        ctx.setLineWidth(max(0.8, s * 0.008))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Center frosted hub disc
    let hubR = s * 0.11
    let hubRect = CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: hubRect)
    ctx.setFillColor(CGColor(red: 0.11, green: 0.11, blue: 0.14, alpha: 0.94))
    ctx.fillPath()
    ctx.addEllipse(in: hubRect)
    ctx.setStrokeColor(CGColor(red: 1, green: 0.80, blue: 0.45, alpha: 0.55))
    ctx.setLineWidth(max(1.0, s * 0.011))
    ctx.strokePath()
    ctx.restoreGState()

    // Tiny glowing citrus core dot
    let dotR = s * 0.036
    ctx.saveGState()
    ctx.setShadow(
        offset: .zero,
        blur: s * 0.024,
        color: CGColor(red: 1, green: 0.65, blue: 0.1, alpha: 0.9)
    )
    ctx.addEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
    ctx.setFillColor(CGColor(red: 1, green: 0.86, blue: 0.42, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Inner glass bevel on squircle perimeter
    ctx.addPath(outerPath)
    let rimRect = squircleRect.insetBy(dx: s * 0.003, dy: s * 0.003)
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(rimPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.20))
    ctx.setLineWidth(max(1.0, s * 0.006))
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()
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
    let fileURL = iconsetURL.appendingPathComponent(filename)
    guard let dest = CGImageDestinationCreateWithURL(fileURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fputs("Failed to create PNG destination for \(filename)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else {
        fputs("Failed to write \(filename)\n", stderr)
        exit(1)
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
