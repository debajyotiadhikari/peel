import AppKit
import Foundation

// MARK: - Key-Capable Borderless Panel for Interactive Shrink Controls

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct ShrinkOptions {
    let targetPct: Int
    let codec: String?       // "h265" | "mp4" | "webm" (video only)
    let maxHeight: Int?      // 1080 | 720 | 480 | nil
}

@MainActor
final class ShrinkSheetController {
    private var panel: KeyablePanel?
    private var slider: NSSlider!
    private var pctLabel: NSTextField!
    private var estimateLabel: NSTextField!
    private var qualityLabel: NSTextField!
    private var confirmBtn: NSButton!
    private var codecPopup: NSPopUpButton?
    private var resPopup: NSPopUpButton?
    private var localKeyMon: Any?

    private var originalBytes: Int64 = 0
    private var isVideo = false
    private var isPDF = false
    private var fileCount = 1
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
        self.fileCount = urls.count
        self.isVideo = !sourceFormats.isEmpty && sourceFormats.allSatisfy { PeelTheme.family(for: $0) == .video }
        self.isPDF = !sourceFormats.isEmpty && sourceFormats.allSatisfy { $0.lowercased() == "pdf" }

        var total: Int64 = 0
        for u in urls {
            if let sz = try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int64 {
                total += sz
            }
        }
        self.originalBytes = max(1, total)

        let w: CGFloat = 384
        let h: CGFloat = isVideo ? 326 : (isPDF ? 276 : 246)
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

        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        bg.material = .popover
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 16
        bg.layer?.borderWidth = 0.75
        bg.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor

        var y = h - 34
        let heading = urls.count == 1 ? "Shrink \(urls[0].lastPathComponent)" : "Shrink \(urls.count) files"
        let titleLbl = NSTextField(labelWithString: heading)
        titleLbl.font = .systemFont(ofSize: 14, weight: .bold)
        titleLbl.lineBreakMode = .byTruncatingMiddle
        titleLbl.frame = NSRect(x: 18, y: y, width: w - 60, height: 20)
        bg.addSubview(titleLbl)

        let xBtn = NSButton(title: "×", target: self, action: #selector(handleCancel))
        xBtn.isBordered = false
        xBtn.font = .systemFont(ofSize: 15, weight: .semibold)
        xBtn.frame = NSRect(x: w - 34, y: y - 2, width: 22, height: 22)
        bg.addSubview(xBtn)

        y -= 18
        let metaText = "Original: \(ByteCountFormatter.string(fromByteCount: originalBytes, countStyle: .file))" +
            (fileCount > 1 ? "  •  Target applies per file" : "")
        let metaLbl = NSTextField(labelWithString: metaText)
        metaLbl.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        metaLbl.textColor = .secondaryLabelColor
        metaLbl.frame = NSRect(x: 18, y: y, width: w - 36, height: 16)
        bg.addSubview(metaLbl)

        // Quick preset chips
        y -= 32
        let chipPcts = [10, 25, 50, 70, 90]
        let chipW: CGFloat = (w - 36 - 4 * 6) / 5
        for (i, pct) in chipPcts.enumerated() {
            let b = NSButton(title: "\(pct)%", target: self, action: #selector(chipTapped(_:)))
            b.tag = pct
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.frame = NSRect(x: 18 + CGFloat(i) * (chipW + 6), y: y, width: chipW, height: 22)
            bg.addSubview(b)
        }

        // Target % Slider
        y -= 28
        slider = NSSlider(value: 50, minValue: 10, maxValue: 95, target: self, action: #selector(sliderChanged))
        slider.frame = NSRect(x: 18, y: y, width: w - 88, height: 20)
        bg.addSubview(slider)

        pctLabel = NSTextField(labelWithString: "50%")
        pctLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        pctLabel.alignment = .right
        pctLabel.frame = NSRect(x: w - 66, y: y, width: 48, height: 20)
        bg.addSubview(pctLabel)

        // Video codec & max resolution selectors
        if isVideo {
            y -= 34
            let cLbl = NSTextField(labelWithString: "Codec:")
            cLbl.font = .systemFont(ofSize: 11.5, weight: .medium)
            cLbl.frame = NSRect(x: 18, y: y + 3, width: 64, height: 18)
            bg.addSubview(cLbl)

            let cPop = NSPopUpButton(frame: NSRect(x: 84, y: y, width: w - 102, height: 24))
            cPop.addItems(withTitles: [
                "H.265 / HEVC (Smallest • QuickTime)",
                "H.264 / MP4 (Most Compatible)",
                "WebM / VP9 (Web Optimized)",
            ])
            bg.addSubview(cPop)
            codecPopup = cPop

            y -= 30
            let rLbl = NSTextField(labelWithString: "Max Size:")
            rLbl.font = .systemFont(ofSize: 11.5, weight: .medium)
            rLbl.frame = NSRect(x: 18, y: y + 3, width: 64, height: 18)
            bg.addSubview(rLbl)

            let rPop = NSPopUpButton(frame: NSRect(x: 84, y: y, width: w - 102, height: 24))
            rPop.addItems(withTitles: ["Keep Original Resolution", "Downscale to 1080p", "Downscale to 720p", "Downscale to 480p"])
            bg.addSubview(rPop)
            resPopup = rPop
        }

        // PDF rasterization warning
        if isPDF {
            y -= 30
            let warn = NSTextField(wrappingLabelWithString: "⚠ Rasterizes pages into JPEG images — removes selectable text, links & form fields.")
            warn.font = .systemFont(ofSize: 10.5, weight: .medium)
            warn.textColor = PeelFamily.image.accentColor
            warn.frame = NSRect(x: 18, y: y - 4, width: w - 36, height: 28)
            bg.addSubview(warn)
        }

        // Live "What to Expect" card
        y -= 60
        let card = NSView(frame: NSRect(x: 18, y: y, width: w - 36, height: 48))
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor

        estimateLabel = NSTextField(labelWithString: "")
        estimateLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        estimateLabel.frame = NSRect(x: 12, y: 24, width: w - 60, height: 16)
        card.addSubview(estimateLabel)

        qualityLabel = NSTextField(labelWithString: "")
        qualityLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        qualityLabel.textColor = .secondaryLabelColor
        qualityLabel.frame = NSRect(x: 12, y: 6, width: w - 60, height: 16)
        card.addSubview(qualityLabel)
        bg.addSubview(card)

        // Footer buttons
        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(handleCancel))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.frame = NSRect(x: 18, y: 14, width: 88, height: 28)
        bg.addSubview(cancelBtn)

        confirmBtn = NSButton(title: "Shrink", target: self, action: #selector(handleConfirm))
        confirmBtn.bezelStyle = .rounded
        confirmBtn.keyEquivalent = "\r"
        confirmBtn.frame = NSRect(x: w - 184, y: 14, width: 166, height: 28)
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

    @objc private func chipTapped(_ sender: NSButton) {
        slider.integerValue = sender.tag
        updateReadout()
    }

    @objc private func sliderChanged() {
        updateReadout()
    }

    private func updateReadout() {
        let pct = slider.integerValue
        pctLabel.stringValue = "\(pct)%"
        let estBytes = max(1024, Int64(Double(originalBytes) * Double(pct) / 100.0))
        let estStr = ByteCountFormatter.string(fromByteCount: estBytes, countStyle: .file)
        let saved = 100 - pct
        estimateLabel.stringValue = "Est. output: ~\(estStr)  (-\(saved)% smaller)"
        confirmBtn.title = "Shrink to ~\(estStr)"

        let hit: String
        if pct >= 80 {
            hit = "● Virtually indistinguishable — safe for archiving"
        } else if pct >= 55 {
            hit = "● Minimal loss — crisp on Retina displays"
        } else if pct >= 35 {
            hit = "● Slight softening in fine detail / fast motion"
        } else if pct >= 18 {
            hit = "● Noticeable compression — good for chat/email"
        } else {
            hit = "● Heavy compression — best for quick previews"
        }
        qualityLabel.stringValue = hit
    }

    @objc private func handleConfirm() {
        let pct = slider.integerValue
        let codec: String? = isVideo ? ["h265", "mp4", "webm"][codecPopup?.indexOfSelectedItem ?? 0] : nil
        let maxH: Int? = isVideo ? [nil, 1080, 720, 480][resPopup?.indexOfSelectedItem ?? 0] : nil
        let cb = onConfirm
        dismiss()
        cb?(ShrinkOptions(targetPct: pct, codec: codec, maxHeight: maxH))
    }

    @objc private func handleCancel() {
        let cb = onCancel
        dismiss()
        cb?()
    }

    func dismiss() {
        if let m = localKeyMon {
            NSEvent.removeMonitor(m)
            localKeyMon = nil
        }
        panel?.orderOut(nil)
        panel = nil
    }
}
