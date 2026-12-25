import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates crisp, honest, layman-friendly GitHub README visuals from Peel v2.0's REAL rendered UI.

let root = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let assets = URL(fileURLWithPath: root).appendingPathComponent("docs/assets")

func loadImg(_ name: String) -> NSImage? {
    NSImage(contentsOf: assets.appendingPathComponent(name))
}

func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) {
        return f
    }
    return base
}

func renderCanvas(width: Int, height: Int, outName: String, draw: (CGContext, CGSize) -> Void) {
    let size = NSSize(width: width, height: height)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gc
    draw(gc.cgContext, size)
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: assets.appendingPathComponent(outName))
        print("Wrote docs/assets/\(outName)")
    }
}

func drawText(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, align: NSTextAlignment = .left, lineSpacing: CGFloat = 4) {
    let p = NSMutableParagraphStyle()
    p.alignment = align
    p.lineSpacing = lineSpacing
    (text as NSString).draw(in: rect, withAttributes: [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: p,
    ])
}

func drawSymbol(_ name: String, in rect: NSRect, color: NSColor, pointSize: CGFloat, weight: NSFont.Weight = .semibold) {
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight))
    else { return }
    let tinted = NSImage(size: img.size)
    tinted.lockFocus()
    color.set()
    let r = NSRect(origin: .zero, size: img.size)
    img.draw(in: r)
    r.fill(using: .sourceAtop)
    tinted.unlockFocus()
    let drawRect = NSRect(
        x: rect.midX - img.size.width / 2,
        y: rect.midY - img.size.height / 2,
        width: img.size.width,
        height: img.size.height
    )
    tinted.draw(in: drawRect)
}

let accent = NSColor(srgbRed: 1.00, green: 0.37, blue: 0.10, alpha: 1.0)
let ink = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
let muted = NSColor(srgbRed: 0.36, green: 0.38, blue: 0.43, alpha: 1.0)

// ---------------------------------------------------------------------------
// 1. HERO SHOWCASE (2200 x 1040) — Real Peel v2.0 Convert + Tools + Actions Wheels
// ---------------------------------------------------------------------------
renderCanvas(width: 2200, height: 1040, outName: "hero-showcase.png") { ctx, sz in
    let cs = CGColorSpaceCreateDeviceRGB()
    let cols = [
        NSColor(srgbRed: 0.96, green: 0.95, blue: 0.94, alpha: 1).cgColor,
        NSColor(srgbRed: 0.91, green: 0.93, blue: 0.96, alpha: 1).cgColor,
    ] as CFArray
    if let g = CGGradient(colorsSpace: cs, colors: cols, locations: [0, 1]) {
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: sz.height), end: CGPoint(x: sz.width, y: 0), options: [])
    }

    // Subtle warm top-right glow
    let glow = [accent.withAlphaComponent(0.11).cgColor, accent.withAlphaComponent(0.0).cgColor] as CFArray
    if let rg = CGGradient(colorsSpace: cs, colors: glow, locations: [0, 1]) {
        ctx.drawRadialGradient(rg, startCenter: CGPoint(x: 1100, y: 920), startRadius: 0, endCenter: CGPoint(x: 1100, y: 920), endRadius: 720, options: [])
    }

    drawText("DROP.  PEEL.  DONE.", in: NSRect(x: 0, y: 954, width: 2200, height: 34), font: roundedFont(24, .bold), color: accent, align: .center)
    drawText("Convert, shrink & organize any file — right where you work.", in: NSRect(x: 100, y: 882, width: 2000, height: 64), font: roundedFont(50, .bold), color: ink, align: .center)
    drawText("100% offline  •  Free & open source  •  Native macOS Liquid Glass  •  0% idle CPU", in: NSRect(x: 100, y: 836, width: 2000, height: 36), font: roundedFont(25, .medium), color: muted, align: .center)

    let cards: [(img: String, title: String, caption: String, x: CGFloat)] = [
        ("wheel-image.png",      "Convert (Light Mode)",   "41 formats & codecs — HEIC, WebP, H.265, AV1…", 104),
        ("wheel-dark-tools.png", "Smart Tools (Dark Mode)", "Shrink, clean metadata, scan QR, mute, ZIP",     782),
        ("wheel-actions.png",    "Quick File Actions",      "AirDrop, Float Shelf, Copy, Move, Terminal",     1460),
    ]

    for c in cards {
        let cardRect = NSRect(x: c.x, y: 92, width: 636, height: 702)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 34, yRadius: 34)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: NSColor.black.withAlphaComponent(0.14).cgColor)
        NSColor.white.withAlphaComponent(0.92).setFill()
        cardPath.fill()
        ctx.restoreGState()
        NSColor.black.withAlphaComponent(0.08).setStroke()
        cardPath.lineWidth = 1.5
        cardPath.stroke()

        if let im = loadImg(c.img) {
            let imgRect = NSRect(x: c.x + 22, y: 190, width: 592, height: 582)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: imgRect, xRadius: 24, yRadius: 24).addClip()
            im.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
        }

        drawText(c.title, in: NSRect(x: c.x + 28, y: 138, width: 580, height: 34), font: roundedFont(26, .bold), color: ink, align: .center)
        drawText(c.caption, in: NSRect(x: c.x + 28, y: 106, width: 580, height: 28), font: .systemFont(ofSize: 19, weight: .regular), color: muted, align: .center)
    }

    // Footer rounded border frame
    NSColor.black.withAlphaComponent(0.06).setStroke()
    let border = NSBezierPath(rect: NSRect(origin: .zero, size: sz).insetBy(dx: 1, dy: 1))
    border.lineWidth = 2
    border.stroke()
}

// ---------------------------------------------------------------------------
// 2. HOW IT WORKS — 4 Plain-English Steps (2200 x 620)
// ---------------------------------------------------------------------------
renderCanvas(width: 2200, height: 620, outName: "how-it-works.png") { ctx, sz in
    NSColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1).setFill()
    NSRect(origin: .zero, size: sz).fill()

    drawText("HOW PEEL WORKS", in: NSRect(x: 80, y: 540, width: 2040, height: 30), font: roundedFont(21, .bold), color: accent, align: .center)
    drawText("No websites. No uploading. No giant app windows.", in: NSRect(x: 80, y: 478, width: 2040, height: 52), font: roundedFont(42, .bold), color: ink, align: .center)

    let steps: [(num: String, icon: String, title: String, desc: String)] = [
        ("1", "cursorarrow.click.2", "Summon on any file",
         "Right-click in Finder, press ⌃⌥Space, hold Shift / Cmd / Ctrl while dragging, or drop onto the menu bar icon."),
        ("2", "circle.grid.cross", "Pick a glass petal",
         "Hover a format (JPG, WebP, H.265, MP3, PDF), a smart tool (Shrink, Mute, Extract), or a quick action. Press Esc anytime to hide."),
        ("3", "checkmark.shield", "Verified automatically",
         "Peel writes to a temp file and double-checks every byte, pixel, page, or video stream before saving. Corrupt inputs are blocked."),
        ("4", "folder.badge.plus", "Saved right beside it",
         "Your original stays safe and untouched (or optionally moves to Trash). Click Show on the toast to reveal your new file."),
    ]

    let cardW: CGFloat = 472
    let gap: CGFloat = 44
    let startX: CGFloat = (2200 - (cardW * 4 + gap * 3)) / 2

    for (i, st) in steps.enumerated() {
        let x = startX + CGFloat(i) * (cardW + gap)
        let r = NSRect(x: x, y: 56, width: cardW, height: 382)
        let p = NSBezierPath(roundedRect: r, xRadius: 28, yRadius: 28)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: NSColor.black.withAlphaComponent(0.08).cgColor)
        NSColor.white.setFill()
        p.fill()
        ctx.restoreGState()
        NSColor.black.withAlphaComponent(0.07).setStroke()
        p.lineWidth = 1.2
        p.stroke()

        // Step badge circle
        let bRect = NSRect(x: x + 32, y: 350, width: 52, height: 52)
        let bPath = NSBezierPath(ovalIn: bRect)
        accent.setFill()
        bPath.fill()
        drawText(st.num, in: NSRect(x: bRect.minX, y: bRect.minY + 9, width: bRect.width, height: 34), font: roundedFont(26, .bold), color: .white, align: .center)

        // SF Symbol top right
        drawSymbol(st.icon, in: NSRect(x: x + cardW - 92, y: 344, width: 64, height: 64), color: accent.withAlphaComponent(0.85), pointSize: 34)

        drawText(st.title, in: NSRect(x: x + 32, y: 274, width: cardW - 64, height: 42), font: roundedFont(30, .bold), color: ink)
        drawText(st.desc, in: NSRect(x: x + 32, y: 94, width: cardW - 64, height: 170), font: .systemFont(ofSize: 22, weight: .regular), color: muted, lineSpacing: 7)

        // Subtle connecting arrow
        if i < 3 {
            drawSymbol("chevron.right", in: NSRect(x: x + cardW + 4, y: 232, width: gap - 8, height: 32), color: accent.withAlphaComponent(0.65), pointSize: 24, weight: .bold)
        }
    }
}

// ---------------------------------------------------------------------------
// 3. EVERYDAY USE CASES — 6 Cards Anyone Understands (2200 x 1060)
// ---------------------------------------------------------------------------
renderCanvas(width: 2200, height: 1060, outName: "use-cases.png") { ctx, sz in
    NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1).setFill()
    NSRect(origin: .zero, size: sz).fill()

    drawText("WHAT YOU CAN DO WITH PEEL", in: NSRect(x: 80, y: 974, width: 2040, height: 30), font: roundedFont(21, .bold), color: accent, align: .center)
    drawText("Real tasks, solved in seconds — right on your Mac.", in: NSRect(x: 80, y: 910, width: 2040, height: 54), font: roundedFont(44, .bold), color: .white, align: .center)

    let cases: [(icon: String, badge: String, title: String, desc: String)] = [
        ("slider.horizontal.3", "240 MB → 42 MB", "Shrink huge videos & photos",
         "Pick a percentage (10%–95%) or an exact MB target for email, WhatsApp, or Discord. Choose H.265, AV1, WebM, or H.264 with a live preview."),
        ("photo.on.rectangle", "HEIC → JPG / WebP", "Fix iPhone & web images",
         "Turn HEIC shots into universal JPG, transparent PNG, tiny WebP for websites, TIFF, BMP, GIF, or print-ready PDFs without losing rotation."),
        ("speaker.slash", "Instant • Lossless", "Mute video or pull audio",
         "Remove audio tracks from videos in a split second with zero quality loss, or extract MP3, M4A, ALAC, FLAC, WAV, OGG, and Opus."),
        ("doc.on.doc", "PDF Toolkit", "Merge, split & compress PDFs",
         "Combine multiple PDFs into one, split a PDF into individual pages, or shrink large scans — with an honest warning when text is rasterized."),
        ("eye.slash", "Privacy First", "Wipe GPS & camera metadata",
         "Strip hidden location coordinates, camera serial numbers, and timestamps from photos before posting online — while keeping colors & orientation."),
        ("pin", "Stay Organized", "Float Shelf, Zip & Extract",
         "Pin files to a sleek edge shelf (press Space for Quick Look, drag into any app), pack ZIP/TAR.GZ archives, safely extract, or open Terminal."),
    ]

    let cw: CGFloat = 652
    let ch: CGFloat = 372
    let gx: CGFloat = 46
    let gy: CGFloat = 44
    let ox: CGFloat = (2200 - (cw * 3 + gx * 2)) / 2
    let oy: CGFloat = 88

    for (idx, item) in cases.enumerated() {
        let col = idx % 3
        let row = 1 - (idx / 3) // top row first
        let x = ox + CGFloat(col) * (cw + gx)
        let y = oy + CGFloat(row) * (ch + gy)

        let r = NSRect(x: x, y: y, width: cw, height: ch)
        let p = NSBezierPath(roundedRect: r, xRadius: 28, yRadius: 28)
        NSColor(srgbRed: 0.13, green: 0.14, blue: 0.19, alpha: 1).setFill()
        p.fill()
        NSColor.white.withAlphaComponent(0.10).setStroke()
        p.lineWidth = 1.2
        p.stroke()

        // Icon tile
        let tile = NSRect(x: x + 36, y: y + ch - 102, width: 64, height: 64)
        let tp = NSBezierPath(roundedRect: tile, xRadius: 18, yRadius: 18)
        accent.withAlphaComponent(0.18).setFill()
        tp.fill()
        accent.withAlphaComponent(0.45).setStroke()
        tp.lineWidth = 1.2
        tp.stroke()
        drawSymbol(item.icon, in: tile, color: accent, pointSize: 28)

        // Pill badge top right
        let bAttrs: [NSAttributedString.Key: Any] = [.font: roundedFont(16, .bold), .foregroundColor: NSColor(srgbRed: 1, green: 0.68, blue: 0.42, alpha: 1)]
        let bSz = (item.badge as NSString).size(withAttributes: bAttrs)
        let bW = bSz.width + 28
        let bRect = NSRect(x: x + cw - bW - 36, y: y + ch - 86, width: bW, height: 34)
        let bp = NSBezierPath(roundedRect: bRect, xRadius: 17, yRadius: 17)
        NSColor.white.withAlphaComponent(0.08).setFill()
        bp.fill()
        drawText(item.badge, in: NSRect(x: bRect.minX, y: bRect.minY + 6, width: bRect.width, height: 22), font: roundedFont(16, .bold), color: NSColor(srgbRed: 1, green: 0.72, blue: 0.46, alpha: 1), align: .center)

        drawText(item.title, in: NSRect(x: x + 36, y: y + ch - 168, width: cw - 72, height: 42), font: roundedFont(30, .bold), color: .white)
        drawText(item.desc, in: NSRect(x: x + 36, y: y + 32, width: cw - 72, height: 158), font: .systemFont(ofSize: 22, weight: .regular), color: NSColor.white.withAlphaComponent(0.72), lineSpacing: 7)
    }
}
