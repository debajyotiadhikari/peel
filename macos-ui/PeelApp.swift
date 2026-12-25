import AppKit
import ApplicationServices
import QuickLookThumbnailing
import QuickLookUI
import SwiftUI

// MARK: - Floating Glass Toast Pill

final class ToastPanelController {
    private var panel: NSPanel?
    private var dismissTimer: Timer?
    private var showAction: (() -> Void)?
    private var copyAction: (() -> Void)?
    private var quickLookAction: (() -> Void)?
    private var detailsExpanded = false
    private var fullDetail = ""

    func show(
        title: String,
        subtitle: String,
        isSuccess: Bool,
        outputPath: String?,
        errorDetail: String? = nil,
        anchor: NSPoint
    ) {
        dismiss()
        fullDetail = errorDetail ?? ""
        detailsExpanded = false

        let width: CGFloat = 340
        let height: CGFloat = errorDetail == nil ? 64 : 88

        let p = NSPanel(
            contentRect: NSRect(x: anchor.x - width / 2, y: anchor.y - height / 2, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 16
        bg.layer?.borderWidth = 1
        bg.layer?.borderColor = (isSuccess ? PeelTheme.successColor : PeelTheme.errorColor).withAlphaComponent(0.55).cgColor
        bg.appearance = NSAppearance(named: .darkAqua)

        let icon = NSImageView(frame: NSRect(x: 14, y: height - 42, width: 24, height: 24))
        icon.image = NSImage(systemSymbolName: isSuccess ? "checkmark.seal.fill" : "exclamationmark.triangle.fill", accessibilityDescription: nil)
        icon.contentTintColor = isSuccess ? PeelTheme.successColor : PeelTheme.errorColor

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        titleLbl.textColor = .white
        titleLbl.lineBreakMode = .byTruncatingMiddle
        titleLbl.frame = NSRect(x: 46, y: height - 28, width: 215, height: 18)

        let subLbl = NSTextField(labelWithString: subtitle)
        subLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        subLbl.textColor = NSColor.white.withAlphaComponent(0.72)
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.frame = NSRect(x: 46, y: height - 45, width: 215, height: 15)

        bg.addSubview(icon)
        bg.addSubview(titleLbl)
        bg.addSubview(subLbl)

        if let path = outputPath, isSuccess {
            showAction = { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            quickLookAction = { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
            let showBtn = NSButton(title: "Show", target: self, action: #selector(handleShow))
            showBtn.bezelStyle = .rounded
            showBtn.controlSize = .small
            showBtn.frame = NSRect(x: width - 72, y: height - 38, width: 58, height: 24)
            bg.addSubview(showBtn)
        } else if let err = errorDetail, !err.isEmpty {
            let errLbl = NSTextField(wrappingLabelWithString: err)
            errLbl.font = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .regular)
            errLbl.textColor = PeelTheme.errorColor.withAlphaComponent(0.92)
            errLbl.frame = NSRect(x: 14, y: 10, width: width - 86, height: 32)
            bg.addSubview(errLbl)

            let copyBtn = NSButton(title: "Copy", target: self, action: #selector(handleCopy))
            copyBtn.bezelStyle = .rounded
            copyBtn.controlSize = .mini
            copyBtn.frame = NSRect(x: width - 64, y: 14, width: 50, height: 22)
            copyAction = {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(err, forType: .string)
            }
            bg.addSubview(copyBtn)
        }

        let closeBtn = NSButton(title: "×", target: self, action: #selector(dismiss))
        closeBtn.isBordered = false
        closeBtn.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        closeBtn.contentTintColor = NSColor.white.withAlphaComponent(0.55)
        closeBtn.frame = NSRect(x: width - 22, y: height - 22, width: 16, height: 16)
        bg.addSubview(closeBtn)

        p.contentView = bg
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            p.animator().alphaValue = 1
        }
        panel = p

        dismissTimer = Timer.scheduledTimer(withTimeInterval: isSuccess ? 4.2 : 7.0, repeats: false) { [weak self] _ in
            self?.dismiss()
        }
    }

    @objc private func handleShow() { showAction?(); dismiss() }
    @objc private func handleCopy() { copyAction?() }
    @objc func dismiss() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        if let p = panel {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                p.animator().alphaValue = 0
            }, completionHandler: {
                p.orderOut(nil)
            })
            panel = nil
        }
    }
}

// MARK: - Floating Shelf Pocket (carry files across Spaces)

final class ShelfController {
    private var panel: NSPanel?
    private var listView: NSTextField?
    private(set) var items: [URL] = []

    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) {
            items.append(u)
        }
        show()
    }

    func show() {
        if panel == nil {
            let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
            let p = NSPanel(
                contentRect: NSRect(x: screen.maxX - 240, y: screen.minY + 36, width: 224, height: 96),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.level = .floating
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 224, height: 96))
            bg.material = .hudWindow
            bg.blendingMode = .behindWindow
            bg.state = .active
            bg.appearance = NSAppearance(named: .darkAqua)
            bg.wantsLayer = true
            bg.layer?.cornerRadius = 14
            bg.layer?.borderWidth = 1
            bg.layer?.borderColor = PeelFamily.image.accentColor.withAlphaComponent(0.45).cgColor

            let title = NSTextField(labelWithString: "PEEL SHELF")
            title.font = NSFont.systemFont(ofSize: 10, weight: .bold)
            title.textColor = PeelFamily.image.accentColor
            title.frame = NSRect(x: 12, y: 70, width: 120, height: 14)

            let openBtn = NSButton(title: "Reveal", target: self, action: #selector(revealAll))
            openBtn.bezelStyle = .rounded
            openBtn.controlSize = .mini
            openBtn.frame = NSRect(x: 118, y: 66, width: 52, height: 20)

            let clearBtn = NSButton(title: "Clear", target: self, action: #selector(clearAll))
            clearBtn.bezelStyle = .rounded
            clearBtn.controlSize = .mini
            clearBtn.frame = NSRect(x: 172, y: 66, width: 42, height: 20)

            let list = NSTextField(wrappingLabelWithString: "")
            list.font = NSFont.systemFont(ofSize: 11)
            list.textColor = .white
            list.frame = NSRect(x: 12, y: 10, width: 200, height: 52)
            self.listView = list

            bg.addSubview(title)
            bg.addSubview(openBtn)
            bg.addSubview(clearBtn)
            bg.addSubview(list)
            p.contentView = bg
            panel = p
        }
        listView?.stringValue = items.prefix(3).map(\.lastPathComponent).joined(separator: "\n") +
            (items.count > 3 ? "\n+\(items.count - 3) more" : "")
        panel?.orderFrontRegardless()
    }

    @objc private func revealAll() {
        NSWorkspace.shared.activateFileViewerSelecting(items)
    }

    @objc private func clearAll() {
        items.removeAll()
        panel?.orderOut(nil)
    }

    func hide() {
        panel?.orderOut(nil)
    }
}

// MARK: - AppDelegate (3 Context Wheels + Control Center + Shut Down)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let ipc = PeelIPCClient()
    private let toast = ToastPanelController()
    private let shelf = ShelfController()

    private var statusItem: NSStatusItem!
    private var wheelPanel: NSPanel!
    private var wheelView: PeelWheelView!
    private var popover: NSPopover?

    // Gesture & settings state
    private var currentURLs: [URL] = []
    private var currentSourceFormats: [String] = []
    private var currentMode: WheelMode = .convert
    private var currentPreset: PeelPreset = .balanced
    private var themeMode: PeelThemeMode = .obsidianDark
    private var soundEnabled = true
    private var shiftConvertEnabled = true
    private var cmdToolsEnabled = true
    private var ctrlActionsEnabled = true

    private var dragMonitor: Any?
    private var keyMonitor: Any?
    private var mouseUpMonitor: Any?
    private var recentReceipts: [PeelReceiptItem] = []
    private var doctorChecks: [DoctorCheckItem] = []
    private var lastAnchor: NSPoint = .zero
    private var activeJobID: UInt64?
    private var dragArmedTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let icon = NSImage(named: "AppIcon") {
            NSApp.applicationIconImage = icon
        }

        wireIPC()
        ipc.start()
        ipc.doctor()

        buildWheelPanel()
        buildStatusItem()
        installMonitors()

        // First-launch subtle welcome summon so user sees Peel immediately!
        summonWheel(mode: .convert, near: NSEvent.mouseLocation)
    }

    private func wireIPC() {
        ipc.onTargets = { [weak self] _, srcFormats, formats, totalBytes in
            guard let self else { return }
            self.currentSourceFormats = srcFormats
            if self.currentMode == .convert {
                self.wheelView.primaryItems = PeelTheme.buildConvertItems(formats: formats)
            } else if self.currentMode == .tools {
                self.wheelView.primaryItems = PeelTheme.buildToolsItems(urls: self.currentURLs, sourceFormats: srcFormats)
            }
            let badge = self.currentURLs.count == 1
                ? (srcFormats.first?.uppercased() ?? "FILE")
                : "\(self.currentURLs.count) FILES"
            self.wheelView.sourceLabel = badge
            self.wheelView.sourceSublabel = PeelTheme.formatBytes(totalBytes)
            self.wheelView.visualState = .ready
        }

        ipc.onProgress = { [weak self] id, pct, speed, _ in
            guard let self, self.activeJobID == id else { return }
            self.wheelView.visualState = .converting(pct: pct, speed: speed)
        }

        ipc.onVerifying = { [weak self] id, _ in
            guard let self, self.activeJobID == id else { return }
            self.wheelView.visualState = .verifying
        }

        ipc.onCompleted = { [weak self] id, items in
            guard let self, self.activeJobID == id else { return }
            self.activeJobID = nil
            self.recentReceipts.insert(contentsOf: items, at: 0)
            if self.recentReceipts.count > 12 {
                self.recentReceipts = Array(self.recentReceipts.prefix(12))
            }

            let first = items.first
            let name = first.map { URL(fileURLWithPath: $0.receipt.output).lastPathComponent } ?? "Saved"
            let savings = first.map { PeelTheme.relativeSavings($0.savings_pct) } ?? "verified"
            self.wheelView.visualState = .success(label: "DONE", detail: savings)
            PeelTheme.playSound("Pop", enabled: self.soundEnabled)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                self.dismissWheel()
                self.toast.show(
                    title: name,
                    subtitle: "\(items.count) verified • \(savings)",
                    isSuccess: true,
                    outputPath: first?.receipt.output,
                    anchor: self.lastAnchor
                )
            }
        }

        ipc.onFailed = { [weak self] _, stage, detail in
            guard let self else { return }
            self.activeJobID = nil
            self.wheelView.visualState = .failed(message: detail)
            PeelTheme.playSound("Basso", enabled: self.soundEnabled)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                self.dismissWheel()
                self.toast.show(
                    title: "Rejected (\(stage))",
                    subtitle: "No broken file was written.",
                    isSuccess: false,
                    outputPath: nil,
                    errorDetail: detail,
                    anchor: self.lastAnchor
                )
            }
        }

        ipc.onDoctor = { [weak self] checks in
            self?.doctorChecks = checks
        }
    }

    private func buildWheelPanel() {
        let w: CGFloat = 500
        let h: CGFloat = 556
        wheelPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        wheelPanel.isOpaque = false
        wheelPanel.backgroundColor = .clear
        wheelPanel.level = .popUpMenu
        wheelPanel.hasShadow = true
        wheelPanel.isMovableByWindowBackground = true
        wheelPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor

        wheelView = PeelWheelView(frame: NSRect(x: 0, y: 36, width: w, height: 520))
        wheelView.onHaptic = { pattern in
            NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        }
        wheelView.onDragEnteredFiles = { [weak self] urls in
            self?.probeFiles(urls)
        }
        wheelView.onDropExecute = { [weak self] item, urls in
            self?.currentURLs = urls
            self?.execute(item: item)
        }
        wheelView.onClickExecute = { [weak self] item in
            self?.execute(item: item)
        }
        wheelView.onPickFilesRequested = { [weak self] in
            self?.pickFilesAction()
        }
        wheelView.onCancelRequested = { [weak self] in
            self?.cancelOrDismiss()
        }

        // Compact floating glass footer pill: Pick · Hide · Shut Down
        let pillW: CGFloat = 256
        let pillH: CGFloat = 30
        let pill = NSVisualEffectView(frame: NSRect(x: (w - pillW) / 2, y: 6, width: pillW, height: pillH))
        pill.material = .hudWindow
        pill.blendingMode = .behindWindow
        pill.state = .active
        pill.appearance = NSAppearance(named: .darkAqua)
        pill.wantsLayer = true
        pill.layer?.cornerRadius = pillH / 2
        pill.layer?.borderWidth = 1
        pill.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let pickBtn = NSButton(title: "Choose File…", target: self, action: #selector(pickFilesAction))
        pickBtn.isBordered = false
        pickBtn.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        pickBtn.contentTintColor = .white
        pickBtn.frame = NSRect(x: 10, y: 4, width: 92, height: 22)

        let hideBtn = NSButton(title: "Hide", target: self, action: #selector(hideWheelAction))
        hideBtn.isBordered = false
        hideBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        hideBtn.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        hideBtn.frame = NSRect(x: 106, y: 4, width: 48, height: 22)

        let shutBtn = NSButton(title: "⏻ Shut Down", target: self, action: #selector(shutDownAndQuit))
        shutBtn.isBordered = false
        shutBtn.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        shutBtn.contentTintColor = PeelTheme.errorColor
        shutBtn.frame = NSRect(x: 158, y: 4, width: 88, height: 22)

        pill.addSubview(pickBtn)
        pill.addSubview(hideBtn)
        pill.addSubview(shutBtn)

        container.addSubview(wheelView)
        container.addSubview(pill)
        wheelPanel.contentView = container
    }

    @objc private func hideWheelAction() {
        dismissWheel()
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = PeelTheme.menuBarTemplateImage()
            button.toolTip = "Peel — Local File Converter"
            button.action = #selector(toggleControlCenter(_:))
            button.target = self
        }
    }

    @objc private func toggleControlCenter(_ sender: NSStatusBarButton) {
        if let pop = popover, pop.isShown {
            pop.performClose(sender)
            return
        }
        ipc.doctor()
        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 310, height: 390)
        pop.contentViewController = buildControlCenterVC()
        pop.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover = pop
    }

    private func buildControlCenterVC() -> NSViewController {
        let vc = NSViewController()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 310, height: 390))

        // Header
        let header = NSTextField(labelWithString: "Peel")
        header.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        header.frame = NSRect(x: 16, y: 350, width: 120, height: 22)
        root.addSubview(header)

        let openBtn = NSButton(title: "Open Wheel", target: self, action: #selector(openWheelFromMenu))
        openBtn.bezelStyle = .rounded
        openBtn.controlSize = .small
        openBtn.frame = NSRect(x: 132, y: 348, width: 88, height: 24)
        root.addSubview(openBtn)

        let pickBtn = NSButton(title: "Pick…", target: self, action: #selector(pickFilesAction))
        pickBtn.bezelStyle = .rounded
        pickBtn.controlSize = .small
        pickBtn.frame = NSRect(x: 226, y: 348, width: 68, height: 24)
        root.addSubview(pickBtn)

        // Accessibility card
        let trusted = AXIsProcessTrusted()
        let axCard = NSView(frame: NSRect(x: 14, y: 298, width: 282, height: 40))
        axCard.wantsLayer = true
        axCard.layer?.cornerRadius = 8
        axCard.layer?.backgroundColor = (trusted ? PeelTheme.successColor : PeelFamily.image.accentColor).withAlphaComponent(0.14).cgColor
        let axLbl = NSTextField(labelWithString: trusted ? "Drag-Wheel Gestures Active" : "Grant Accessibility for Global Drag")
        axLbl.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        axLbl.frame = NSRect(x: 10, y: 12, width: 196, height: 16)
        axCard.addSubview(axLbl)
        if !trusted {
            let grantBtn = NSButton(title: "Open", target: self, action: #selector(openAccessibilitySettings))
            grantBtn.bezelStyle = .rounded
            grantBtn.controlSize = .mini
            grantBtn.frame = NSRect(x: 218, y: 10, width: 54, height: 20)
            axCard.addSubview(grantBtn)
        }
        root.addSubview(axCard)

        // Doctor pills
        let docTitle = NSTextField(labelWithString: "ENGINES")
        docTitle.font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
        docTitle.textColor = .secondaryLabelColor
        docTitle.frame = NSRect(x: 16, y: 274, width: 120, height: 14)
        root.addSubview(docTitle)

        let summaryText = doctorChecks.isEmpty
            ? "Checking local tools…"
            : doctorChecks.map { "\($0.ok ? "●" : "○") \($0.name.replacingOccurrences(of: "/usr/bin/", with: ""))" }.joined(separator: "   ")
        let docSummary = NSTextField(wrappingLabelWithString: summaryText)
        docSummary.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        docSummary.textColor = doctorChecks.allSatisfy(\.ok) ? PeelTheme.successColor : .labelColor
        docSummary.frame = NSRect(x: 16, y: 242, width: 278, height: 30)
        root.addSubview(docSummary)

        // Toggles
        let t1 = makeCheckbox("Shift + Drag  →  Convert Wheel", checked: shiftConvertEnabled, y: 206, action: #selector(toggleShift))
        let t2 = makeCheckbox("Cmd + Drag    →  Tools Wheel", checked: cmdToolsEnabled, y: 184, action: #selector(toggleCmd))
        let t3 = makeCheckbox("Ctrl + Drag   →  Actions Wheel", checked: ctrlActionsEnabled, y: 162, action: #selector(toggleCtrl))
        let t4 = makeCheckbox("Subtle sound feedback", checked: soundEnabled, y: 136, action: #selector(toggleSound))
        let t5 = makeCheckbox("Dark Obsidian Glass (off = Match System)", checked: themeMode == .obsidianDark, y: 114, action: #selector(toggleTheme))
        [t1, t2, t3, t4, t5].forEach { root.addSubview($0) }

        // Recent Receipts
        let recTitle = NSTextField(labelWithString: "RECENT VERIFIED")
        recTitle.font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
        recTitle.textColor = .secondaryLabelColor
        recTitle.frame = NSRect(x: 16, y: 90, width: 150, height: 14)
        root.addSubview(recTitle)

        let recText = recentReceipts.isEmpty
            ? "No conversions yet this session."
            : recentReceipts.prefix(2).map { "✓ \(URL(fileURLWithPath: $0.receipt.output).lastPathComponent)  (\(PeelTheme.relativeSavings($0.savings_pct)))" }.joined(separator: "\n")
        let recLbl = NSTextField(wrappingLabelWithString: recText)
        recLbl.font = NSFont.systemFont(ofSize: 10.5)
        recLbl.textColor = .secondaryLabelColor
        recLbl.frame = NSRect(x: 16, y: 54, width: 278, height: 34)
        root.addSubview(recLbl)

        // Divider + Prominent Shut Down Button
        let sep = NSBox(frame: NSRect(x: 14, y: 46, width: 282, height: 1))
        sep.boxType = .separator
        root.addSubview(sep)

        let shutBtn = NSButton(title: "Shut Down Peel", target: self, action: #selector(shutDownAndQuit))
        shutBtn.bezelStyle = .rounded
        shutBtn.contentTintColor = .systemRed
        shutBtn.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        shutBtn.imagePosition = .imageLeading
        shutBtn.frame = NSRect(x: 14, y: 10, width: 282, height: 28)
        root.addSubview(shutBtn)

        vc.view = root
        return vc
    }

    private func makeCheckbox(_ title: String, checked: Bool, y: CGFloat, action: Selector) -> NSButton {
        let btn = NSButton(checkboxWithTitle: title, target: self, action: action)
        btn.state = checked ? .on : .off
        btn.font = NSFont.systemFont(ofSize: 11.5)
        btn.frame = NSRect(x: 16, y: y, width: 278, height: 18)
        return btn
    }

    // MARK: - Global Gesture Monitors

    private func installMonitors() {
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let desired: WheelMode?
            if flags.contains(.shift) { desired = .convert }
            else if flags.contains(.command) { desired = .tools }
            else if flags.contains(.control) { desired = .actions }
            else { desired = nil }

            guard let mode = desired else { return }
            let pb = NSPasteboard(name: .drag)
            guard (pb.types ?? []).contains(.fileURL) else { return }

            Task { @MainActor in
                guard let self else { return }
                if mode == .convert && !self.shiftConvertEnabled { return }
                if mode == .tools && !self.cmdToolsEnabled { return }
                if mode == .actions && !self.ctrlActionsEnabled { return }
                guard !self.wheelPanel.isVisible else { return }

                // 90ms drag hysteresis prevents accidental popups
                if self.dragArmedTimer == nil {
                    self.dragArmedTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: false) { _ in
                        Task { @MainActor in
                            self.dragArmedTimer = nil
                            let mouse = NSEvent.mouseLocation
                            let dragPB = NSPasteboard(name: .drag)
                            self.summonWheel(mode: mode, near: mouse)
                            if let urls = dragPB.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
                                self.probeFiles(urls)
                            }
                        }
                    }
                }
            }
        }

        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            Task { @MainActor in
                self?.dragArmedTimer?.invalidate()
                self?.dragArmedTimer = nil
            }
        }

        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            Task { @MainActor in
                guard let self, self.wheelPanel.isVisible else { return }
                if event.keyCode == 53 { // Esc
                    self.cancelOrDismiss()
                } else if event.keyCode == 58 || event.modifierFlags.contains(.option) {
                    self.currentPreset = self.currentPreset.next()
                    self.wheelView.preset = self.currentPreset
                }
            }
        }
    }

    private func summonWheel(mode: WheelMode, near mouse: NSPoint) {
        currentMode = mode
        wheelView.mode = mode
        wheelView.themeMode = themeMode
        wheelView.preset = currentPreset

        if mode == .actions {
            wheelView.primaryItems = PeelTheme.buildActionItems()
            wheelView.sourceLabel = "ACTIONS"
            wheelView.sourceSublabel = "drop to run"
            wheelView.visualState = .ready
        } else if mode == .convert && currentURLs.isEmpty {
            wheelView.primaryItems = []
            wheelView.sourceLabel = "DROP"
            wheelView.sourceSublabel = "Shift / Cmd / Ctrl"
            wheelView.visualState = .idle
        }

        // Clamp cleanly inside screen.visibleFrame so wheel never clips on edges/multi-monitor!
        let w: CGFloat = 500
        let h: CGFloat = 556
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        var cx = mouse.x
        var cy = mouse.y
        if let vf = screen?.visibleFrame {
            cx = min(max(cx, vf.minX + w / 2), vf.maxX - w / 2)
            cy = min(max(cy, vf.minY + h / 2), vf.maxY - h / 2)
        }
        lastAnchor = NSPoint(x: cx, y: cy)
        wheelPanel.setFrameOrigin(NSPoint(x: cx - w / 2, y: cy - h / 2))
        wheelPanel.orderFrontRegardless()
        wheelView.triggerBloom()
    }

    private func dismissWheel() {
        wheelPanel.orderOut(nil)
    }

    private func cancelOrDismiss() {
        if activeJobID != nil {
            ipc.cancel()
            activeJobID = nil
        }
        dismissWheel()
    }

    private func probeFiles(_ urls: [URL]) {
        currentURLs = urls
        wheelView.visualState = .probing
        loadThumbnail(for: urls[0])
        if currentMode == .actions {
            wheelView.primaryItems = PeelTheme.buildActionItems()
            wheelView.sourceLabel = urls.count == 1 ? urls[0].pathExtension.uppercased() : "\(urls.count) FILES"
            wheelView.sourceSublabel = "pick action"
            wheelView.visualState = .ready
            return
        }
        _ = ipc.probeTargets(paths: urls.map(\.path))
    }

    private func loadThumbnail(for url: URL) {
        let req = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 120, height: 120),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateRepresentations(for: req) { [weak self] rep, _, _ in
            guard let img = rep?.nsImage else { return }
            DispatchQueue.main.async {
                self?.wheelView.thumbnail = img
            }
        }
    }

    private func execute(item: WheelItem) {
        let paths = currentURLs.map(\.path)
        guard !paths.isEmpty else { return }
        PeelTheme.playSound("Tink", enabled: soundEnabled)

        switch item.actionKind {
        case .group:
            break

        case .convert(let fmt):
            wheelView.visualState = .converting(pct: 2, speed: nil)
            activeJobID = ipc.convert(paths: paths, to: fmt, preset: currentPreset)

        case .compress:
            wheelView.visualState = .converting(pct: 2, speed: nil)
            activeJobID = ipc.compress(paths: paths, preset: .compact)

        case .stripMetadata:
            wheelView.visualState = .verifying
            activeJobID = ipc.stripMetadata(paths: paths)

        case .makeArchive(let fmt):
            wheelView.visualState = .verifying
            activeJobID = ipc.archiveCreate(paths: paths, to: fmt)

        case .mergePDF:
            wheelView.visualState = .verifying
            let urls = currentURLs
            let outURL = urls[0].deletingLastPathComponent().appendingPathComponent("Merged.pdf")
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["merge-pdfs", "--inputs"] + urls.map(\.path) + ["--output", outURL.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0 {
                        self.toast.show(title: outURL.lastPathComponent, subtitle: "PDFs merged & verified", isSuccess: true, outputPath: outURL.path, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "PDF merge failed", subtitle: "Original PDFs untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                    }
                }
            }

        case .splitPDF:
            wheelView.visualState = .verifying
            let src = currentURLs[0]
            let outDir = src.deletingLastPathComponent().appendingPathComponent("\(src.deletingPathExtension().lastPathComponent)-pages")
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["split-pdf", "--input", src.path, "--output-dir", outDir.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0 {
                        self.toast.show(title: outDir.lastPathComponent, subtitle: "Split into verified pages", isSuccess: true, outputPath: outDir.path, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "PDF split failed", subtitle: "Original PDF untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                    }
                }
            }

        case .readQR:
            wheelView.visualState = .verifying
            let src = currentURLs[0]
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["read-qr", "--input", src.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0,
                       let data = res.stdout.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let codes = obj["codes"] as? [String],
                       let first = codes.first {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(first, forType: .string)
                        self.toast.show(title: "QR Copied", subtitle: first, isSuccess: true, outputPath: nil, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "No QR Code Found", subtitle: "Nothing detected in image", isSuccess: false, outputPath: nil, anchor: self.lastAnchor)
                    }
                }
            }

        case .airdrop:
            dismissWheel()
            if let service = NSSharingService(named: .sendViaAirDrop) {
                service.perform(withItems: currentURLs)
            }

        case .shelf:
            shelf.add(currentURLs)
            dismissWheel()

        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
            dismissWheel()
            toast.show(title: "Path Copied", subtitle: paths[0], isSuccess: true, outputPath: nil, anchor: lastAnchor)

        case .openTerminal:
            let dir = currentURLs[0].deletingLastPathComponent()
            NSWorkspace.shared.open([dir], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration())
            dismissWheel()

        case .quickLook:
            NSWorkspace.shared.open(currentURLs[0])
            dismissWheel()
        }
    }

    // MARK: - Control Center Actions

    @objc private func openWheelFromMenu() {
        popover?.performClose(nil)
        summonWheel(mode: .convert, near: NSEvent.mouseLocation)
    }

    @objc private func pickFilesAction() {
        popover?.performClose(nil)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            summonWheel(mode: .convert, near: NSEvent.mouseLocation)
            probeFiles(panel.urls)
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleShift(_ s: NSButton) { shiftConvertEnabled = (s.state == .on) }
    @objc private func toggleCmd(_ s: NSButton) { cmdToolsEnabled = (s.state == .on) }
    @objc private func toggleCtrl(_ s: NSButton) { ctrlActionsEnabled = (s.state == .on) }
    @objc private func toggleSound(_ s: NSButton) { soundEnabled = (s.state == .on) }
    @objc private func toggleTheme(_ s: NSButton) {
        themeMode = (s.state == .on) ? .obsidianDark : .matchSystem
        wheelView.themeMode = themeMode
    }

    @objc private func shutDownAndQuit() {
        popover?.performClose(nil)
        dismissWheel()
        toast.dismiss()
        shelf.hide()
        let client = self.ipc
        DispatchQueue.global(qos: .userInitiated).async {
            client.shutdownAndWait()
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

@main
enum PeelMain {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}
