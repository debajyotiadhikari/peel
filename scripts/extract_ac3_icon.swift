import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Extracts AC-3 (rightmost icon) from the Nano Banana 3-icon sheet into a crisp
// transparent-background macOS HIG squircle AppIcon.icns + 1024px preview PNG.

let args = CommandLine.arguments
guard args.count >= 4 else {
    fputs("usage: extract_ac3_icon.swift <sheet.jpg> <out.icns> <out.png>\n", stderr)
    exit(1)
}
let sheetURL = URL(fileURLWithPath: args[1])
let icnsURL = URL(fileURLWithPath: args[2])
let previewURL = URL(fileURLWithPath: args[3])

guard let src = CGImageSourceCreateWithURL(sheetURL as CFURL, nil),
      let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil)
else {
    fputs("Failed to load sheet image\n", stderr)
    exit(1)
}

let W = sheet.width
let H = sheet.height
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
var rgba = [UInt8](repeating: 0, count: W * H * 4)
guard let scanCtx = CGContext(
    data: &rgba, width: W, height: H,
    bitsPerComponent: 8, bytesPerRow: W * 4,
    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { exit(1) }
scanCtx.draw(sheet, in: CGRect(x: 0, y: 0, width: W, height: H))

func px(_ x: Int, _ y: Int) -> (Int, Int, Int) {
    let i = (y * W + x) * 4
    return (Int(rgba[i]), Int(rgba[i+1]), Int(rgba[i+2]))
}

// Sample bright studio background near top-right corner
let bg = px(W - 12, 12)

// Find dark anodized squircle bounds of AC-3 (exclude soft outer drop shadow & caption text below!)
let xStart = Int(Double(W) * 0.65)
let yStart = Int(Double(H) * 0.16)
let yEnd   = Int(Double(H) * 0.72)

var minX = W, maxX = 0, minY = H, maxY = 0
for y in yStart..<yEnd {
    for x in xStart..<W {
        let (r, g, b) = px(x, y)
        let diff = abs(r - bg.0) + abs(g - bg.1) + abs(b - bg.2)
        // Strict threshold skips faint outer shadow so crop hugs the real titanium squircle edge!
        if diff > 140 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}

print("AC-3 raw squircle bounds: (\(minX), \(minY)) -> (\(maxX), \(maxY)) size=\(maxX - minX + 1)x\(maxY - minY + 1)")

// Make square crop centered on detected squircle (inset 2px to avoid any light halo fringe)
let bw = maxX - minX + 1
let bh = maxY - minY + 1
let side = min(bw, bh) - 2
let cx = (minX + maxX) / 2
let cy = (minY + maxY) / 2
let cropRect = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
guard let cropped = sheet.cropping(to: cropRect) else {
    fputs("Failed to crop AC-3\n", stderr)
    exit(1)
}

func renderIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    guard let ctx = CGContext(
        data: nil, width: pixelSize, height: pixelSize,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Standard Apple macOS HIG squircle canvas padding (9.2%)
    let pad = s * 0.092
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cr = rect.width * 0.2237
    let squircle = CGPath(roundedRect: rect, cornerWidth: cr, cornerHeight: cr, transform: nil)

    // Soft grounded macOS Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.020),
        blur: s * 0.042,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip photorealistic AC-3 cleanly inside exact macOS HIG squircle!
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    ctx.draw(cropped, in: rect.insetBy(dx: -s * 0.008, dy: -s * 0.008))

    // Delicate specular outer edge bevel
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(0.8, s * 0.005))
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()
}

func savePNG(_ img: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "icon", code: 1)
    }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "icon", code: 2)
    }
}

let iconsetURL = icnsURL.deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

for (name, px) in sizes {
    guard let img = renderIcon(pixelSize: px) else { exit(1) }
    try savePNG(img, to: iconsetURL.appendingPathComponent(name))
    if px == 1024 { try savePNG(img, to: previewURL) }
}

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsURL.path]
try p.run()
p.waitUntilExit()
if p.terminationStatus != 0 { exit(1) }
try? FileManager.default.removeItem(at: iconsetURL)
print("Generated AC-3 AppIcon.icns and \(previewURL.path)")
