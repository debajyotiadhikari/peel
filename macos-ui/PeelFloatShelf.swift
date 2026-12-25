import AppKit
import QuickLookThumbnailing
import QuickLookUI

// MARK: - Peel v2.0 Edge-Docked Floating Glass Shelf (Drag-Out + Space Quick Look)

private final class ShelfItemView: NSView, NSDraggingSource {
    let url: URL
    var isSelected: Bool = false { didSet { needsDisplay = true } }
    var onSelect: ((URL) -> Void)?
    var onRemove: ((URL) -> Void)?
    private var thumbImage: NSImage?
    private var mouseDownPoint: NSPoint?

    init(url: URL, frame: NSRect) {
        self.url = url
        super.init(frame: frame)
        wantsLayer = true
        self.thumbImage = NSWorkspace.shared.icon(forFile: url.path)
        let req = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 112, height: 112),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateRepresentations(for: req) { [weak self] rep, _, _ in
            guard let img = rep?.nsImage else { return }
            DispatchQueue.main.async {
                self?.thumbImage = img
                self?.needsDisplay = true
            }
        }
        toolTip = url.lastPathComponent
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let card = bounds.insetBy(dx: 4, dy: 3)
        let path = NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10)
        (isSelected ? PeelTokens.accentSolid.withAlphaComponent(0.18) : NSColor.labelColor.withAlphaComponent(0.05)).setFill()
        path.fill()
        (isSelected ? PeelTokens.accentSolid : NSColor.separatorColor.withAlphaComponent(0.35)).setStroke()
        path.lineWidth = isSelected ? 1.5 : 0.6
        path.stroke()

        if let img = thumbImage {
            let tRect = NSRect(x: card.midX - 20, y: card.maxY - 46, width: 40, height: 40)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: tRect, xRadius: 7, yRadius: 7).addClip()
            img.draw(in: tRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
        }

        let name = url.lastPathComponent as NSString
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        p.lineBreakMode = .byTruncatingMiddle
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.0, weight: .medium),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: p,
        ]
        name.draw(in: NSRect(x: card.minX + 4, y: card.minY + 4, width: card.width - 8, height: 14), withAttributes: attrs)

        // Small corner remove button (×)
        let xRect = removeButtonRect()
        let xBg = NSBezierPath(ovalIn: xRect)
        NSColor.black.withAlphaComponent(0.55).setFill()
        xBg.fill()
        let xAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.0, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let xStr = "×" as NSString
        let xSize = xStr.size(withAttributes: xAttrs)
        xStr.draw(at: NSPoint(x: xRect.midX - xSize.width / 2, y: xRect.midY - xSize.height / 2 - 0.5), withAttributes: xAttrs)
    }

    private func removeButtonRect() -> NSRect {
        NSRect(x: bounds.maxX - 20, y: bounds.maxY - 18, width: 14, height: 14)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if removeButtonRect().insetBy(dx: -3, dy: -3).contains(pt) {
            onRemove?(url)
            return
        }
        mouseDownPoint = pt
        onSelect?(url)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        window?.makeKey()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let cur = convert(event.locationInWindow, from: nil)
        if hypot(cur.x - start.x, cur.y - start.y) < 4 { return }
        mouseDownPoint = nil
        guard FileManager.default.fileExists(atPath: url.path) else {
            onRemove?(url)
            return
        }

        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let img = thumbImage ?? NSWorkspace.shared.icon(forFile: url.path)
        item.setDraggingFrame(NSRect(x: cur.x - 24, y: cur.y - 24, width: 48, height: 48), contents: img)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move] : .copy
    }
}

@MainActor
final class FloatShelfController: NSObject, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var panel: KeyablePanel?
    private var stackView: NSStackView?
    private var files: [URL] = []
    private var selectedURL: URL?
    private var localKeyMon: Any?

    func add(urls: [URL]) {
        for u in urls where !files.contains(u) {
            files.append(u)
        }
        if selectedURL == nil { selectedURL = files.first }
        show()
    }

    func show() {
        files.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        if let sel = selectedURL, !files.contains(sel) { selectedURL = files.first }
        guard !files.isEmpty else { dismiss(); return }
        if panel == nil { buildPanel() }
        rebuildItems()
        guard let p = panel else { return }

        if let vf = NSScreen.main?.visibleFrame {
            let h = min(vf.height - 80, max(150, CGFloat(min(files.count, 6)) * 72 + 76))
            p.setFrame(NSRect(x: vf.maxX - 116, y: vf.midY - h / 2, width: 104, height: h), display: true)
        }
        p.orderFrontRegardless()
        installKeyMonitor()
    }

    private func buildPanel() {
        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 104, height: 260),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .floating
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let dark = PeelTheme.isDarkAppearance(mode: .matchSystem)
        let bg = PeelGlassFactory.makeGlassView(frame: NSRect(x: 0, y: 0, width: 104, height: 260), dark: dark)
        PeelGlassFactory.setCornerRadius(18, on: bg)
        bg.autoresizingMask = [.width, .height]
        bg.layer?.borderWidth = 0.75
        bg.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor

        let header = NSTextField(labelWithString: "SHELF")
        header.font = PeelTokens.roundedFont(size: 9.5, weight: .bold)
        header.textColor = .secondaryLabelColor
        header.frame = NSRect(x: 12, y: 234, width: 52, height: 14)
        header.autoresizingMask = [.minYMargin]
        bg.addSubview(header)

        let closeBtn = NSButton(title: "×", target: self, action: #selector(handleClose))
        closeBtn.isBordered = false
        closeBtn.font = .systemFont(ofSize: 13, weight: .semibold)
        closeBtn.contentTintColor = .secondaryLabelColor
        closeBtn.frame = NSRect(x: 74, y: 231, width: 20, height: 20)
        closeBtn.autoresizingMask = [.minYMargin, .minXMargin]
        bg.addSubview(closeBtn)

        let scroll = NSScrollView(frame: NSRect(x: 4, y: 34, width: 96, height: 192))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.autoresizingMask = [.width, .height]

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = stack
        bg.addSubview(scroll)
        self.stackView = stack

        let hint = NSTextField(labelWithString: "Space · Look")
        hint.font = .systemFont(ofSize: 8.5, weight: .medium)
        hint.textColor = .tertiaryLabelColor
        hint.alignment = .center
        hint.frame = NSRect(x: 6, y: 12, width: 92, height: 14)
        hint.autoresizingMask = [.maxYMargin]
        bg.addSubview(hint)

        p.contentView = bg
        self.panel = p
    }

    private func rebuildItems() {
        guard let stack = stackView else { return }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        for url in files {
            let v = ShelfItemView(url: url, frame: NSRect(x: 0, y: 0, width: 90, height: 68))
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: 90).isActive = true
            v.heightAnchor.constraint(equalToConstant: 68).isActive = true
            v.isSelected = (url == selectedURL)
            v.onSelect = { [weak self] picked in
                self?.selectedURL = picked
                self?.stackView?.arrangedSubviews.compactMap { $0 as? ShelfItemView }.forEach {
                    $0.isSelected = ($0.url == picked)
                }
            }
            v.onRemove = { [weak self] removed in
                guard let self else { return }
                self.files.removeAll { $0 == removed }
                if self.selectedURL == removed { self.selectedURL = self.files.first }
                if self.files.isEmpty { self.dismiss() } else { self.rebuildItems() }
            }
            stack.addArrangedSubview(v)
        }
        stack.frame = NSRect(x: 0, y: 0, width: 90, height: max(180, CGFloat(files.count) * 72))
    }

    private func installKeyMonitor() {
        guard localKeyMon == nil else { return }
        localKeyMon = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            guard let self, self.panel?.isVisible == true, self.panel?.isKeyWindow == true else { return ev }
            if ev.keyCode == 49 { // Space -> Quick Look!
                self.toggleQuickLook()
                return nil
            }
            if ev.keyCode == 53 {
                self.handleClose()
                return nil
            }
            return ev
        }
    }

    private func toggleQuickLook() {
        guard let ql = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists() && ql.isVisible {
            ql.orderOut(nil)
        } else {
            ql.dataSource = self
            ql.delegate = self
            ql.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { files.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        files[index] as NSURL
    }

    @objc private func handleClose() {
        dismiss()
    }

    func dismiss() {
        if let m = localKeyMon { NSEvent.removeMonitor(m); localKeyMon = nil }
        panel?.orderOut(nil)
        panel = nil
        files.removeAll()
        selectedURL = nil
    }
}
