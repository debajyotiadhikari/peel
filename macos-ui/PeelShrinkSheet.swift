import AppKit
import Foundation
import QuickLookThumbnailing

// MARK: - Key-Capable Borderless Panel

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct ShrinkOptions {
    let targetPct: Int
    let targetBytes: Int64?
    let codec: String?       // "h265" | "av1" | "webm" | "mp4"
    let maxHeight: Int?      // 1080 | 720 | 480 | nil
}

@MainActor
final class ShrinkSheetController {
    private var panel: KeyablePanel?
    private var previewView: NSImageView!
    private var pillLabel: NSTextField!
    private var modeSeg: NSSegmentedControl!
    private var slider: NSSlider!
    private var pctLabel: NSTextField!
    private var mbField: NSTextField!
    private var qualityLabel: NSTextField!
    private var confirmBtn: NSButton!
    private var codecSeg: NSSegmentedControl?
    private var resPopup: NSPopUpButton?
    private var localKeyMon: Any?

    private var originalBytes: Int64 = 0
    private var isVideo = false
    private var isPDF = false
    private var targetInMB = false
    private var onConfirm: ((ShrinkOptions) -> Void)?
    private var onCancel: (() -> Void)?

    func show(
        urls: [URL],
        sourceFormats: [String],
        anchor: NSPoint,
        onConfirm: @escaping (ShrinkOptions) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        dismiss()
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        self.targetInMB = false
        self.isVideo = !sourceFormats.isEmpty && sourceFormats.allSatisfy { PeelTheme.family(for: $0) == .video }
        self.isPDF = !sourceFormats.isEmpty && sourceFormats.allSatisfy { $0.lowercased() == "pdf" }

        var total: Int64 = 0
        for u in urls {
            if let sz = try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int64 {
                total += sz
            }
        }
        self.originalBytes = max(1, total)

        let w: CGFloat = 392
        let h: CGFloat = isVideo ? 464 : (isPDF ? 406 : 378)
        let p = KeyablePanel(
            contentRect: NSRect(x: anchor.x - w / 2, y: anchor.y - h / 2, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .popUpMenu
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let dark = PeelTheme.isDarkAppearance(mode: .matchSystem)
        let bg = PeelGlassFactory.makeGlassView(frame: NSRect(x: 0, y: 0, width: w, height: h), dark: dark)
        PeelGlassFactory.setCornerRadius(22, on: bg)
        bg.layer?.borderWidth = 0.75
        bg.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.42).cgColor

        // Titlebar
        var y = h - 34
        let closeBtn = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")!, target: self, action: #selector(handleCancel))
        closeBtn.isBordered = false
        closeBtn.contentTintColor = .secondaryLabelColor
        closeBtn.frame = NSRect(x: 14, y: y, width: 22, height: 22)
        bg.addSubview(closeBtn)

        let heading = urls.count == 1 ? "Shrink — \(urls[0].lastPathComponent)" : "Shrink — \(urls.count) files"
        let titleLbl = NSTextField(labelWithString: heading)
        titleLbl.font = PeelTokens.roundedFont(size: 13.5, weight: .bold)
        titleLbl.alignment = .center
        titleLbl.lineBreakMode = .byTruncatingMiddle
        titleLbl.frame = NSRect(x: 42, y: y + 1, width: w - 84, height: 20)
        bg.addSubview(titleLbl)

        // Live preview hero card with before/after size pill
        y -= 158
        let hero = NSView(frame: NSRect(x: 16, y: y, width: w - 32, height: 148))
        hero.wantsLayer = true
        hero.layer?.cornerRadius = 14
        hero.layer?.masksToBounds = true
        hero.layer?.backgroundColor = NSColor.black.withAlphaComponent(dark ? 0.35 : 0.08).cgColor

        previewView = NSImageView(frame: hero.bounds)
        previewView.imageScaling = .scaleProportionallyUpOrDown
        previewView.image = NSWorkspace.shared.icon(forFile: urls[0].path)
        hero.addSubview(previewView)

        let pillWrap = NSVisualEffectView(frame: NSRect(x: 10, y: 10, width: 228, height: 26))
        pillWrap.material = .hudWindow
        pillWrap.blendingMode = .withinWindow
        pillWrap.state = .active
        pillWrap.wantsLayer = true
        pillWrap.layer?.cornerRadius = 13
        pillWrap.layer?.borderWidth = 0.6
        pillWrap.layer?.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor

        pillLabel = NSTextField(labelWithString: "")
        pillLabel.font = PeelTokens.monoDigits(size: 10.5, weight: .semibold)
        pillLabel.textColor = .white
        pillLabel.alignment = .center
        pillLabel.frame = NSRect(x: 8, y: 5, width: 212, height: 16)
        pillWrap.addSubview(pillLabel)
        hero.addSubview(pillWrap)

        // Signature Peel-Back curled corner accent on preview top-right!
        let curl = PeelCornerCurlView(frame: NSRect(x: hero.bounds.width - 48, y: hero.bounds.height - 48, width: 48, height: 48))
        hero.addSubview(curl)
        bg.addSubview(hero)

        // Load high-res QuickLook thumbnail asynchronously
        let req = QLThumbnailGenerator.Request(
            fileAt: urls[0],
            size: CGSize(width: 720, height: 320),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateRepresentations(for: req) { [weak self] rep, _, _ in
            guard let img = rep?.nsImage else { return }
            DispatchQueue.main.async { self?.previewView?.image = img }
        }

        // Mode toggle (% vs Exact MB)
        y -= 34
        modeSeg = NSSegmentedControl(labels: ["By Percentage (%)", "Target Size (MB)"], trackingMode: .selectOne, target: self, action: #selector(modeChanged))
        modeSeg.selectedSegment = 0
        modeSeg.frame = NSRect(x: 16, y: y, width: w - 32, height: 24)
        bg.addSubview(modeSeg)

        // 1-Click Everyday Upload Limit Chips (KB/MB + %)
        y -= 32
        let uploadChips: [(String, Int)] = [
            ("200 KB", -200),
            ("2 MB", -2048),
            ("10 MB", -10240),
            ("25 MB", -25600),
            ("50%", 50),
            ("75%", 75),
        ]
        let chipW: CGFloat = (w - 32 - 5 * 5) / 6
        for (i, spec) in uploadChips.enumerated() {
            let b = NSButton(title: spec.0, target: self, action: #selector(chipTapped(_:)))
            b.tag = spec.1
            b.bezelStyle = .rounded
            b.controlSize = .mini
            b.frame = NSRect(x: 16 + CGFloat(i) * (chipW + 5), y: y, width: chipW, height: 22)
            bg.addSubview(b)
        }

        // Slider + value readout
        y -= 32
        slider = NSSlider(value: 50, minValue: 10, maxValue: 95, target: self, action: #selector(sliderChanged))
        slider.frame = NSRect(x: 16, y: y, width: w - 102, height: 20)
        bg.addSubview(slider)

        pctLabel = NSTextField(labelWithString: "50%")
        pctLabel.font = PeelTokens.monoDigits(size: 13, weight: .bold)
        pctLabel.alignment = .right
        pctLabel.frame = NSRect(x: w - 82, y: y + 1, width: 66, height: 20)
        bg.addSubview(pctLabel)

        mbField = NSTextField(string: String(format: "%.1f", max(0.1, Double(originalBytes) * 0.5 / 1_048_576.0)))
        mbField.font = PeelTokens.monoDigits(size: 12, weight: .semibold)
        mbField.alignment = .right
        mbField.isHidden = true
        mbField.target = self
        mbField.action = #selector(mbChanged)
        mbField.frame = NSRect(x: w - 88, y: y - 1, width: 72, height: 22)
        bg.addSubview(mbField)

        // Video Codec Segmented Control (includes AV1!) + Max Resolution
        if isVideo {
            y -= 38
            let cSeg = NSSegmentedControl(labels: ["H.265", "AV1", "WebM", "H.264"], trackingMode: .selectOne, target: nil, action: nil)
            cSeg.selectedSegment = 0
            cSeg.frame = NSRect(x: 16, y: y, width: 208, height: 26)
            bg.addSubview(cSeg)
            codecSeg = cSeg

            let rPop = NSPopUpButton(frame: NSRect(x: 232, y: y, width: w - 248, height: 26))
            rPop.addItems(withTitles: ["Original", "1080p", "720p", "480p"])
            bg.addSubview(rPop)
            resPopup = rPop
        }

        if isPDF {
            y -= 34
            let warn = NSTextField(wrappingLabelWithString: "⚠ Rasterizes pages to JPEG — removes selectable text, links & forms.")
            warn.font = .systemFont(ofSize: 10.5, weight: .medium)
            warn.textColor = PeelTokens.accentSolid
            warn.frame = NSRect(x: 16, y: y, width: w - 32, height: 28)
            bg.addSubview(warn)
        }

        // Bottom bar: quality note + Solar Tangerine primary button
        let sep = NSBox(frame: NSRect(x: 16, y: 54, width: w - 32, height: 1))
        sep.boxType = .separator
        bg.addSubview(sep)

        qualityLabel = NSTextField(labelWithString: "")
        qualityLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        qualityLabel.textColor = .secondaryLabelColor
        qualityLabel.lineBreakMode = .byTruncatingTail
        qualityLabel.frame = NSRect(x: 16, y: 20, width: w - 188, height: 16)
        bg.addSubview(qualityLabel)

        confirmBtn = NSButton(title: "Shrink", target: self, action: #selector(handleConfirm))
        confirmBtn.bezelStyle = .rounded
        confirmBtn.bezelColor = PeelTokens.accentSolid
        confirmBtn.contentTintColor = .white
        confirmBtn.keyEquivalent = "\r"
        confirmBtn.frame = NSRect(x: w - 168, y: 14, width: 152, height: 28)
        bg.addSubview(confirmBtn)

        p.contentView = bg
        updateReadout()
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel = p

        localKeyMon = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            if ev.keyCode == 53 { self?.handleCancel(); return nil }
            return ev
        }
    }

    @objc private func modeChanged() {
        targetInMB = (modeSeg.selectedSegment == 1)
        pctLabel.isHidden = targetInMB
        mbField.isHidden = !targetInMB
        slider.isHidden = targetInMB
        updateReadout()
    }

    @objc private func chipTapped(_ sender: NSButton) {
        if sender.tag < 0 {
            // Exact KB/MB upload limit preset (negative tag encodes KB!)
            let kb = Double(-sender.tag)
            modeSeg.selectedSegment = 1
            targetInMB = true
            pctLabel.isHidden = true
            mbField.isHidden = false
            slider.isHidden = true
            mbField.stringValue = kb < 1024 ? String(format: "%.2f", kb / 1024.0) : String(format: "%.0f", kb / 1024.0)
        } else {
            modeSeg.selectedSegment = 0
            targetInMB = false
            pctLabel.isHidden = false
            mbField.isHidden = true
            slider.isHidden = false
            slider.integerValue = sender.tag
        }
        updateReadout()
    }

    @objc private func sliderChanged() { updateReadout() }
    @objc private func mbChanged() { updateReadout() }

    private func computedTarget() -> (pct: Int, bytes: Int64) {
        if targetInMB {
            let mb = max(0.05, Double(mbField.stringValue) ?? 1.0)
            let bytes = max(1024, Int64(mb * 1_048_576.0))
            let pct = Int(max(5, min(98, (Double(bytes) / Double(originalBytes) * 100.0).rounded())))
            return (pct, bytes)
        } else {
            let pct = slider.integerValue
            let bytes = max(1024, Int64(Double(originalBytes) * Double(pct) / 100.0))
            return (pct, bytes)
        }
    }

    private func updateReadout() {
        let (pct, estBytes) = computedTarget()
        pctLabel.stringValue = "\(pct)%"
        let origStr = ByteCountFormatter.string(fromByteCount: originalBytes, countStyle: .file)
        let estStr = ByteCountFormatter.string(fromByteCount: estBytes, countStyle: .file)
        let saved = max(0, 100 - pct)

        pillLabel.stringValue = "\(origStr)  →  ~\(estStr) (-\(saved)%)"
        confirmBtn.title = "Shrink to ~\(estStr)"

        if pct >= 80 {
            qualityLabel.stringValue = "● Virtually lossless"
        } else if pct >= 55 {
            qualityLabel.stringValue = "● Minimal loss — crisp"
        } else if pct >= 35 {
            qualityLabel.stringValue = "● Slight softening"
        } else if pct >= 18 {
            qualityLabel.stringValue = "● Noticeable (chat/web)"
        } else {
            qualityLabel.stringValue = "● Heavy compression"
        }
    }

    @objc private func handleConfirm() {
        let (pct, bytes) = computedTarget()
        let codec: String? = isVideo ? ["h265", "av1", "webm", "mp4"][codecSeg?.selectedSegment ?? 0] : nil
        let maxH: Int? = isVideo ? [nil, 1080, 720, 480][resPopup?.indexOfSelectedItem ?? 0] : nil
        let cb = onConfirm
        dismiss()
        cb?(ShrinkOptions(targetPct: pct, targetBytes: targetInMB ? bytes : nil, codec: codec, maxHeight: maxH))
    }

    @objc private func handleCancel() {
        let cb = onCancel
        dismiss()
        cb?()
    }

    func dismiss() {
        if let m = localKeyMon { NSEvent.removeMonitor(m); localKeyMon = nil }
        panel?.orderOut(nil)
        panel = nil
    }
}

/// Signature translucent tangerine "peel-back" curled corner badge.
private final class PeelCornerCurlView: NSView {
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let w = bounds.width
        let h = bounds.height

        // Darkened folded reveal underneath
        let back = CGMutablePath()
        back.move(to: CGPoint(x: 0, y: h))
        back.addLine(to: CGPoint(x: w, y: h))
        back.addLine(to: CGPoint(x: w, y: 0))
        back.closeSubpath()
        ctx.addPath(back)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.24).cgColor)
        ctx.fillPath()

        // Glowing curled tangerine glass flap
        let flap = CGMutablePath()
        flap.move(to: CGPoint(x: 0, y: h))
        flap.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w * 0.25, y: h * 0.25))
        flap.addQuadCurve(to: CGPoint(x: 0, y: h), control: CGPoint(x: w * 0.62, y: h * 0.62))
        flap.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: -2, height: -3), blur: 6, color: NSColor.black.withAlphaComponent(0.32).cgColor)
        ctx.addPath(flap)
        ctx.clip()
        let cs = CGColorSpaceCreateDeviceRGB()
        let cols = [
            NSColor(srgbRed: 1.0, green: 0.72, blue: 0.22, alpha: 0.92).cgColor,
            NSColor(srgbRed: 1.0, green: 0.37, blue: 0.10, alpha: 0.95).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: cols, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
        }
        ctx.restoreGState()

        ctx.addPath(flap)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.62).cgColor)
        ctx.setLineWidth(1.0)
        ctx.strokePath()
    }
}
