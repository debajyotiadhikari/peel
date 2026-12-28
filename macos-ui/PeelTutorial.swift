import Cocoa

struct PeelTutorialStep {
    let icon: String
    let badge: String
    let title: String
    let body: String
    let tip: String
}

final class PeelTutorialWindowController: NSWindowController {
    private static let seenKey = "peel.hasSeenTutorial.v1"

    static var hasSeen: Bool {
        get { UserDefaults.standard.bool(forKey: seenKey) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey) }
    }

    private let steps: [PeelTutorialStep] = [
        PeelTutorialStep(
            icon: "shield.lefthalf.filled",
            badge: "STEP 1 OF 5 · PRIVATE & OFFLINE",
            title: "Meet Peel — Zero Uploads",
            body: "Peel lives quietly in your Mac's menu bar and processes every file right on your computer. Your photos, videos, and PDFs never leave your Mac, and your originals stay untouched by default.",
            tip: "Look for the small Peel icon in the top-right menu bar."
        ),
        PeelTutorialStep(
            icon: "keyboard",
            badge: "STEP 2 OF 5 · HOW TO OPEN",
            title: "Open the Wheel in 4 Easy Ways",
            body: "• Select any file in Finder and press ⌃⌥Space (Control + Option + Space).\n• Right-click any file → Quick Actions / Services → Peel.\n• Hold Shift (Convert), ⌘ (Tools), or ⌃ (Actions) while dragging a file.\n• Click the menu bar icon to open the Drop Wheel.",
            tip: "Press Esc anytime to close the wheel instantly."
        ),
        PeelTutorialStep(
            icon: "dial.medium.fill",
            badge: "STEP 3 OF 5 · CONVERT & SHRINK",
            title: "Convert, Shrink & Edit in One Click",
            body: "Hover over any glass petal and click. Switch modes at the bottom:\n• Convert — JPG, PNG, WebP, HEIC, MP4, H.265, AV1, WebM, MP3, FLAC, PDF & more.\n• Tools — Shrink to exact MB or %, Trim, Mute, Merge PDFs, OCR, Remove BG, Clean GPS.\n• Actions — AirDrop, Float Shelf, Copy Path, Open Terminal.",
            tip: "Shrink Studio includes a Never-Bigger Guard so files never grow."
        ),
        PeelTutorialStep(
            icon: "tray.and.arrow.up.fill",
            badge: "STEP 4 OF 5 · FLOAT SHELF",
            title: "Pin Files & Drag to Any App",
            body: "Choose Float from Actions to pin files to a translucent edge shelf. Press Space to preview with Quick Look, or grab a thumbnail card and drag it straight into WhatsApp Web, Mail, or Slack.",
            tip: "Click × on any item to clear it when you're done."
        ),
        PeelTutorialStep(
            icon: "power",
            badge: "STEP 5 OF 5 · YOU'RE READY",
            title: "You're All Set",
            body: "Try selecting any photo or video in Finder and pressing ⌃⌥Space right now.\n\nNeed a refresher later? Click the Peel menu bar icon and choose Guide anytime. Click Shut Down whenever you want Peel completely stopped.",
            tip: "Peel is free, open source (MIT), and uses 0% CPU while idle."
        )
    ]

    private var currentIndex = 0
    private var iconView: NSImageView!
    private var badgeLabel: NSTextField!
    private var titleLabel: NSTextField!
    private var bodyLabel: NSTextField!
    private var tipLabel: NSTextField!
    private var dotsStack: NSStackView!
    private var backBtn: NSButton!
    private var nextBtn: NSButton!
    private var onTryNow: (() -> Void)?

    init(onTryNow: (() -> Void)? = nil) {
        self.onTryNow = onTryNow
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Welcome to Peel"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.center()
        super.init(window: win)
        buildUI()
        renderStep()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildUI() {
        guard let win = window else { return }

        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 540, height: 420))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active

        let accent = NSColor(srgbRed: 1.0, green: 0.369, blue: 0.102, alpha: 1.0)

        let iconBg = NSView(frame: NSRect(x: 234, y: 318, width: 72, height: 72))
        iconBg.wantsLayer = true
        iconBg.layer?.cornerRadius = 20
        iconBg.layer?.backgroundColor = accent.withAlphaComponent(0.14).cgColor
        iconBg.layer?.borderWidth = 1
        iconBg.layer?.borderColor = accent.withAlphaComponent(0.35).cgColor
        effect.addSubview(iconBg)

        iconView = NSImageView(frame: NSRect(x: 18, y: 18, width: 36, height: 36))
        iconView.contentTintColor = accent
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconBg.addSubview(iconView)

        badgeLabel = NSTextField(labelWithString: "")
        badgeLabel.font = .systemFont(ofSize: 11, weight: .bold)
        badgeLabel.textColor = accent
        badgeLabel.alignment = .center
        badgeLabel.frame = NSRect(x: 36, y: 286, width: 468, height: 18)
        effect.addSubview(badgeLabel)

        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 25, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .center
        titleLabel.frame = NSRect(x: 36, y: 248, width: 468, height: 34)
        effect.addSubview(titleLabel)

        bodyLabel = NSTextField(wrappingLabelWithString: "")
        bodyLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        bodyLabel.textColor = .labelColor
        bodyLabel.alignment = .left
        bodyLabel.frame = NSRect(x: 48, y: 116, width: 444, height: 122)
        effect.addSubview(bodyLabel)

        let tipBox = NSView(frame: NSRect(x: 48, y: 74, width: 444, height: 34))
        tipBox.wantsLayer = true
        tipBox.layer?.cornerRadius = 10
        tipBox.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        effect.addSubview(tipBox)

        tipLabel = NSTextField(labelWithString: "")
        tipLabel.font = .systemFont(ofSize: 12, weight: .medium)
        tipLabel.textColor = .secondaryLabelColor
        tipLabel.alignment = .center
        tipLabel.frame = NSRect(x: 10, y: 8, width: 424, height: 18)
        tipBox.addSubview(tipLabel)

        dotsStack = NSStackView(frame: NSRect(x: 210, y: 30, width: 120, height: 14))
        dotsStack.orientation = .horizontal
        dotsStack.alignment = .centerY
        dotsStack.distribution = .equalCentering
        dotsStack.spacing = 8
        effect.addSubview(dotsStack)

        backBtn = NSButton(title: "Back", target: self, action: #selector(goBack))
        backBtn.bezelStyle = .rounded
        backBtn.frame = NSRect(x: 44, y: 22, width: 84, height: 30)
        effect.addSubview(backBtn)

        nextBtn = NSButton(title: "Next", target: self, action: #selector(goNext))
        nextBtn.bezelStyle = .rounded
        nextBtn.keyEquivalent = "\r"
        nextBtn.bezelColor = accent
        nextBtn.frame = NSRect(x: 384, y: 22, width: 112, height: 30)
        effect.addSubview(nextBtn)

        win.contentView = effect
    }

    func showTutorial(resetToFirst: Bool = true) {
        if resetToFirst { currentIndex = 0 }
        renderStep()
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func renderStep() {
        let step = steps[currentIndex]
        let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: step.icon, accessibilityDescription: step.title)?.withSymbolConfiguration(cfg)
        badgeLabel.stringValue = step.badge
        titleLabel.stringValue = step.title
        bodyLabel.stringValue = step.body
        tipLabel.stringValue = step.tip

        backBtn.isEnabled = currentIndex > 0
        nextBtn.title = (currentIndex == steps.count - 1) ? "Get Started" : "Next"

        dotsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let accent = NSColor(srgbRed: 1.0, green: 0.369, blue: 0.102, alpha: 1.0)
        for i in 0..<steps.count {
            let dot = NSView(frame: NSRect(x: 0, y: 0, width: i == currentIndex ? 18 : 8, height: 8))
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.widthAnchor.constraint(equalToConstant: i == currentIndex ? 18 : 8).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 8).isActive = true
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 4
            dot.layer?.backgroundColor = (i == currentIndex ? accent : NSColor.tertiaryLabelColor).cgColor
            dotsStack.addArrangedSubview(dot)
        }
    }

    @objc private func goBack() {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        renderStep()
    }

    @objc private func goNext() {
        if currentIndex < steps.count - 1 {
            currentIndex += 1
            renderStep()
        } else {
            Self.hasSeen = true
            window?.orderOut(nil)
            onTryNow?()
        }
    }
}
