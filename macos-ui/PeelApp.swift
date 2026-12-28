import AppKit
import ApplicationServices
import Carbon.HIToolbox
import QuickLookThumbnailing

// MARK: - Floating Liquid Glass Toast Pill

final class ToastPanelController {
    private var panel: NSPanel?
    private var dismissTimer: Timer?
    private var showAction: (() -> Void)?
    private var copyAction: (() -> Void)?

    func show(
        title: String,
        subtitle: String,
        isSuccess: Bool,
        outputPath: String?,
        errorDetail: String? = nil,
        duration: Double = 4.0,
        anchor: NSPoint
    ) {
        dismiss()
        let width: CGFloat = 340
        let height: CGFloat = errorDetail == nil ? 62 : 90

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

        let dark = PeelTheme.isDarkAppearance(mode: .matchSystem)
        let bg = PeelGlassFactory.makeGlassView(frame: NSRect(x: 0, y: 0, width: width, height: height), dark: dark)
        PeelGlassFactory.setCornerRadius(16, on: bg)
        bg.layer?.borderWidth = 0.75
        bg.layer?.borderColor = (isSuccess ? PeelTokens.success : PeelTokens.error).withAlphaComponent(0.55).cgColor

        let icon = NSImageView(frame: NSRect(x: 14, y: height - 42, width: 22, height: 22))
        icon.image = NSImage(systemSymbolName: isSuccess ? "checkmark.seal.fill" : "exclamationmark.triangle.fill", accessibilityDescription: nil)
        icon.contentTintColor = isSuccess ? PeelTokens.success : PeelTokens.error

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = PeelTokens.roundedFont(size: 12.5, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.lineBreakMode = .byTruncatingMiddle
        titleLbl.frame = NSRect(x: 44, y: height - 27, width: 215, height: 18)

        let subLbl = NSTextField(labelWithString: subtitle)
        subLbl.font = PeelTokens.monoDigits(size: 10.5, weight: .regular)
        subLbl.textColor = .secondaryLabelColor
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.frame = NSRect(x: 44, y: height - 44, width: 215, height: 15)

        bg.addSubview(icon)
        bg.addSubview(titleLbl)
        bg.addSubview(subLbl)

        if let path = outputPath, isSuccess {
            showAction = { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            let showBtn = NSButton(title: "Show", target: self, action: #selector(handleShow))
            showBtn.bezelStyle = .rounded
            showBtn.controlSize = .small
            showBtn.frame = NSRect(x: width - 76, y: height - 38, width: 58, height: 24)
            bg.addSubview(showBtn)
        } else if let err = errorDetail, !err.isEmpty {
            let errLbl = NSTextField(wrappingLabelWithString: err)
            errLbl.font = .monospacedSystemFont(ofSize: 9.5, weight: .regular)
            errLbl.textColor = PeelTokens.error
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
        closeBtn.font = .systemFont(ofSize: 13, weight: .semibold)
        closeBtn.contentTintColor = .tertiaryLabelColor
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

        dismissTimer = Timer.scheduledTimer(withTimeInterval: isSuccess ? duration : 7.0, repeats: false) { [weak self] _ in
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
            }, completionHandler: { p.orderOut(nil) })
            panel = nil
        }
    }
}

// MARK: - Menu Bar Drop Target View

final class StatusItemDropView: NSView {
    var onDropFiles: (([URL]) -> Void)?
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

// MARK: - Scoped Carbon Hotkeys (Zero Accessibility Permission Needed!)

private var gHotKeyRef: EventHotKeyRef?
private var gEscHotKeyRef: EventHotKeyRef?
private var gHotKeyHandler: (() -> Void)?
private var gEscHotKeyHandler: (() -> Void)?
private var gCarbonInstalled = false

private func installCarbonDispatcherIfNeeded() {
    guard !gCarbonInstalled else { return }
    gCarbonInstalled = true
    var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var hkID = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
        if hkID.id == 1 {
            gHotKeyHandler?()
        } else if hkID.id == 2 {
            gEscHotKeyHandler?()
        }
        return noErr
    }, 1, &eventType, nil, nil)
}

// MARK: - AppDelegate (Peel v2.0 Silent Background Daemon)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let ipc = PeelIPCClient()
    private let toast = ToastPanelController()
    private let shrinkSheet = ShrinkSheetController()
    private let floatShelf = FloatShelfController()
    private let settings = PeelSettings.shared

    private var statusItem: NSStatusItem!
    private var wheelPanel: KeyablePanel!
    private var wheelView: PeelWheelView!
    private var popover: NSPopover?
    private var settingsWC: SettingsWindowController?
    private var tutorialWC: PeelTutorialWindowController?

    private var currentURLs: [URL] = []
    private var currentSourceFormats: [String] = []
    private var currentTargetFormats: [String] = []
    private var currentTotalBytes: Int = 0
    private var currentMode: WheelMode = .convert
    private var currentPreset: PeelPreset = .balanced
    private var recentReceipts: [PeelReceiptItem] = []
    private var doctorChecks: [DoctorCheckItem] = []
    private var lastAnchor: NSPoint = .zero
    private var activeJobID: UInt64?
    private var activeProbeID: UInt64?
    private var activeJobWasDestructiveReplaceCandidate = false
    private var lastDragChangeCount: Int = NSPasteboard(name: .drag).changeCount
    private var dragMonitor: Any?
    private var localKeyMonitor: Any?
    private var clickOutsideMonitor: Any?
    private var mouseUpMonitor: Any?
    private var dragArmedTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let icon = NSImage(named: "AppIcon") {
            NSApp.applicationIconImage = icon
        }

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        currentPreset = PeelPreset(rawValue: settings.defaultPreset) ?? .balanced
        settings.onChanged = { [weak self] in
            self?.applySettings()
        }

        wireIPC()
        buildWheelPanel()
        buildStatusItem()
        installMonitors()
        registerGlobalHotkey()

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            self.ipc.doctor()
        }

        if !PeelTutorialWindowController.hasSeen {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.openTutorial()
            }
        }
    }

    private func resolveThemeMode() -> PeelThemeMode {
        switch settings.appearance {
        case "dark": return .obsidianDark
        case "light": return .lightFrosted
        default: return .matchSystem
        }
    }

    private func applySettings() {
        wheelView?.themeMode = resolveThemeMode()
        currentPreset = PeelPreset(rawValue: settings.defaultPreset) ?? .balanced
        wheelView?.preset = currentPreset
    }

    private func refreshWheelItemsForCurrentMode() {
        wheelView.mode = currentMode
        switch currentMode {
        case .convert:
            if currentURLs.isEmpty {
                wheelView.primaryItems = []
                wheelView.sourceLabel = "Drop files"
                wheelView.sourceSublabel = "or click to browse"
                wheelView.visualState = .idle
            } else {
                let pinned = pinnedForSource(currentSourceFormats.first ?? "")
                wheelView.primaryItems = PeelTheme.buildConvertItems(
                    formats: currentTargetFormats,
                    pinned: pinned,
                    sourceFormats: currentSourceFormats,
                    fileCount: currentURLs.count
                )
                updateSourcePillLabel()
                wheelView.visualState = .ready
            }
        case .tools:
            if currentURLs.isEmpty {
                wheelView.primaryItems = []
                wheelView.sourceLabel = "Drop files"
                wheelView.sourceSublabel = "or click to browse"
                wheelView.visualState = .idle
            } else {
                wheelView.primaryItems = PeelTheme.buildToolsItems(urls: currentURLs, sourceFormats: currentSourceFormats)
                updateSourcePillLabel()
                wheelView.visualState = .ready
            }
        case .actions:
            wheelView.primaryItems = PeelTheme.buildActionItems()
            if currentURLs.isEmpty {
                wheelView.sourceLabel = "Actions"
                wheelView.sourceSublabel = "drop a file"
            } else {
                updateSourcePillLabel()
            }
            wheelView.visualState = .ready
        }
    }

    private func updateSourcePillLabel() {
        if currentURLs.count == 1 {
            wheelView.sourceLabel = currentURLs[0].lastPathComponent
        } else {
            wheelView.sourceLabel = "\(currentURLs.count) files"
        }
        wheelView.sourceSublabel = PeelTheme.formatBytes(currentTotalBytes)
    }

    private func wireIPC() {
        ipc.onTargets = { [weak self] id, srcFormats, formats, totalBytes in
            guard let self, self.activeProbeID == nil || self.activeProbeID == id else { return }
            self.activeProbeID = nil
            self.currentSourceFormats = srcFormats
            self.currentTargetFormats = formats
            self.currentTotalBytes = totalBytes
            self.refreshWheelItemsForCurrentMode()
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
            if self.recentReceipts.count > 10 { self.recentReceipts = Array(self.recentReceipts.prefix(10)) }

            // Optional recoverable Replace Original -> Trash (only when enabled in Settings & verified!)
            if self.activeJobWasDestructiveReplaceCandidate && self.settings.replaceOriginalTrash {
                for item in items where item.receipt.verified {
                    if let srcPath = item.receipt.source, srcPath != item.receipt.output {
                        try? FileManager.default.trashItem(at: URL(fileURLWithPath: srcPath), resultingItemURL: nil)
                    }
                }
            }
            self.activeJobWasDestructiveReplaceCandidate = false

            let first = items.first
            let name = first.map { URL(fileURLWithPath: $0.receipt.output).lastPathComponent } ?? "Saved"
            let savings = first.map { PeelTheme.relativeSavings($0.savings_pct) } ?? "verified"
            self.wheelView.visualState = .success(label: "DONE", detail: savings)
            PeelTheme.playSound("Pop", enabled: self.settings.soundEnabled)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) {
                self.dismissWheel()
                self.toast.show(
                    title: name,
                    subtitle: "\(items.count) verified • \(savings)",
                    isSuccess: true,
                    outputPath: first?.receipt.output,
                    duration: self.settings.toastDurationSecs,
                    anchor: self.lastAnchor
                )
            }
        }

        ipc.onFailed = { [weak self] id, stage, detail in
            guard let self else { return }
            if let active = self.activeJobID, id != 0 && id != active { return }
            self.activeJobID = nil
            self.activeJobWasDestructiveReplaceCandidate = false
            self.wheelView.visualState = .failed(message: detail)
            PeelTheme.playSound("Basso", enabled: self.settings.soundEnabled)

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
            guard let self else { return }
            self.doctorChecks = checks
            self.settingsWC?.updateDoctor(checks)
        }
    }

    private func pinnedForSource(_ ext: String) -> [String] {
        switch PeelTheme.family(for: ext) {
        case .image:    return settings.pinnedImages
        case .video:    return settings.pinnedVideos
        case .audio:    return settings.pinnedAudios
        case .document: return settings.pinnedDocuments
        default:        return []
        }
    }

    private func buildWheelPanel() {
        let w = PeelTokens.canvasWidth
        let h = PeelTokens.canvasHeight
        wheelPanel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        wheelPanel.isOpaque = false
        wheelPanel.backgroundColor = .clear
        wheelPanel.level = .popUpMenu
        wheelPanel.hasShadow = false
        wheelPanel.isMovableByWindowBackground = false // Never fight wedge clicks!
        wheelPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        wheelView = PeelWheelView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        wheelView.themeMode = resolveThemeMode()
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
        wheelView.onBrowseRequested = { [weak self] in
            self?.browseAndLoadIntoWheel()
        }
        wheelView.onModeSwitchRequested = { [weak self] mode in
            guard let self else { return }
            self.currentMode = mode
            self.refreshWheelItemsForCurrentMode()
        }
        wheelView.onCancelRequested = { [weak self] in
            self?.cancelOrDismiss()
        }
        wheelView.onCloseRequested = { [weak self] in
            self?.cancelOrDismiss()
        }

        wheelPanel.contentView = wheelView
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = PeelTheme.menuBarTemplateImage()
            button.toolTip = "Peel — Right-click in Finder, press ⌃⌥Space, or drag files here"

            let dropOverlay = StatusItemDropView(frame: button.bounds)
            dropOverlay.autoresizingMask = [.width, .height]
            dropOverlay.onDropFiles = { [weak self] urls in
                guard let self else { return }
                let mouse = NSEvent.mouseLocation
                self.summonWheel(mode: .convert, near: NSPoint(x: mouse.x, y: mouse.y - 230), isDrag: false)
                self.probeFiles(urls)
            }
            dropOverlay.onClick = { [weak self] in
                self?.toggleControlCenter()
            }
            button.addSubview(dropOverlay)
        }
    }

    // MARK: - Native Menu Bar Control Center Popover

    private func toggleControlCenter() {
        guard let button = statusItem.button else { return }
        if let pop = popover, pop.isShown {
            pop.performClose(button)
            return
        }
        ipc.doctor()
        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 296, height: 300)
        pop.contentViewController = buildControlCenterVC()
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = pop
    }

    private func buildControlCenterVC() -> NSViewController {
        let vc = NSViewController()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 296, height: 300))

        let title = NSTextField(labelWithString: "Peel")
        title.font = PeelTokens.roundedFont(size: 15, weight: .bold)
        title.frame = NSRect(x: 16, y: 262, width: 60, height: 22)
        root.addSubview(title)

        let statusDot = NSTextField(labelWithString: "● Ready")
        statusDot.font = .systemFont(ofSize: 10.5, weight: .medium)
        statusDot.textColor = PeelTokens.success
        statusDot.frame = NSRect(x: 56, y: 264, width: 80, height: 16)
        root.addSubview(statusDot)

        let gearBtn = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")!, target: self, action: #selector(openSettings))
        gearBtn.isBordered = false
        gearBtn.frame = NSRect(x: 256, y: 260, width: 26, height: 24)
        root.addSubview(gearBtn)

        let convertBtn = NSButton(title: "Convert Files…", target: self, action: #selector(pickFilesAction))
        convertBtn.bezelStyle = .rounded
        convertBtn.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        convertBtn.imagePosition = .imageLeading
        convertBtn.frame = NSRect(x: 14, y: 222, width: 132, height: 28)
        root.addSubview(convertBtn)

        let clipBtn = NSButton(title: "Peel Clipboard", target: self, action: #selector(peelClipboardAction))
        clipBtn.bezelStyle = .rounded
        clipBtn.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
        clipBtn.imagePosition = .imageLeading
        clipBtn.frame = NSRect(x: 152, y: 222, width: 130, height: 28)
        root.addSubview(clipBtn)

        let wheelBtn = NSButton(title: "Show Drop Wheel", target: self, action: #selector(openWheelFromMenu))
        wheelBtn.bezelStyle = .rounded
        wheelBtn.controlSize = .small
        wheelBtn.frame = NSRect(x: 14, y: 194, width: 268, height: 22)
        root.addSubview(wheelBtn)

        let hint = NSTextField(wrappingLabelWithString: "Right-click any file → Quick Actions  •  ⌃⌥Space\nZero setup: FFmpeg, WebP & ExifTool bundled")
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 16, y: 158, width: 264, height: 32)
        root.addSubview(hint)

        let sep1 = NSBox(frame: NSRect(x: 14, y: 152, width: 268, height: 1))
        sep1.boxType = .separator
        root.addSubview(sep1)

        let recTitle = NSTextField(labelWithString: "RECENT VERIFIED")
        recTitle.font = .systemFont(ofSize: 9.5, weight: .bold)
        recTitle.textColor = .tertiaryLabelColor
        recTitle.frame = NSRect(x: 16, y: 130, width: 160, height: 14)
        root.addSubview(recTitle)

        let recBody = recentReceipts.isEmpty
            ? "No conversions yet this session."
            : recentReceipts.prefix(3).map {
                "✓ \(URL(fileURLWithPath: $0.receipt.output).lastPathComponent)  (\(PeelTheme.relativeSavings($0.savings_pct)))"
            }.joined(separator: "\n")
        let recLbl = NSTextField(wrappingLabelWithString: recBody)
        recLbl.font = .systemFont(ofSize: 11)
        recLbl.textColor = .secondaryLabelColor
        recLbl.frame = NSRect(x: 16, y: 74, width: 264, height: 50)
        root.addSubview(recLbl)

        let sep2 = NSBox(frame: NSRect(x: 14, y: 52, width: 268, height: 1))
        sep2.boxType = .separator
        root.addSubview(sep2)

        let prefBtn = NSButton(title: "Settings…", target: self, action: #selector(openSettings))
        prefBtn.bezelStyle = .rounded
        prefBtn.controlSize = .small
        prefBtn.frame = NSRect(x: 14, y: 14, width: 84, height: 26)
        root.addSubview(prefBtn)

        let guideBtn = NSButton(title: "Guide", target: self, action: #selector(openTutorial))
        guideBtn.bezelStyle = .rounded
        guideBtn.controlSize = .small
        guideBtn.frame = NSRect(x: 102, y: 14, width: 70, height: 26)
        root.addSubview(guideBtn)

        let shutBtn = NSButton(title: "Shut Down", target: self, action: #selector(shutDownAndQuit))
        shutBtn.bezelStyle = .rounded
        shutBtn.controlSize = .small
        shutBtn.contentTintColor = .systemRed
        shutBtn.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        shutBtn.imagePosition = .imageLeading
        shutBtn.frame = NSRect(x: 178, y: 14, width: 104, height: 26)
        root.addSubview(shutBtn)

        vc.view = root
        return vc
    }

    // MARK: - Trigger 1: Finder Right-Click (`NSServices`)

    @objc func peelConvertService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
        probeFiles(urls)
    }

    @objc func peelCompressService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        currentURLs = urls
        lastAnchor = NSEvent.mouseLocation
        activeJobWasDestructiveReplaceCandidate = false
        activeJobID = ipc.compress(paths: urls.map(\.path), preset: .compact)
    }

    @objc func peelStripMetadataService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        currentURLs = urls
        lastAnchor = NSEvent.mouseLocation
        activeJobWasDestructiveReplaceCandidate = false
        activeJobID = ipc.stripMetadata(paths: urls.map(\.path))
    }

    @objc func peelArchiveZipService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        currentURLs = urls
        lastAnchor = NSEvent.mouseLocation
        activeJobWasDestructiveReplaceCandidate = false
        activeJobID = ipc.archiveCreate(paths: urls.map(\.path), to: "zip")
    }

    // MARK: - Trigger 2: Carbon Global Hotkey (`⌃⌥Space`) + Scoped Escape (Zero Accessibility Needed!)

    private func registerGlobalHotkey() {
        installCarbonDispatcherIfNeeded()
        gHotKeyHandler = { [weak self] in
            Task { @MainActor in self?.invokeOnFinderSelection() }
        }
        gEscHotKeyHandler = { [weak self] in
            Task { @MainActor in
                guard let self, self.wheelPanel.isVisible else { return }
                self.cancelOrDismiss()
            }
        }
        let hotKeyID = EventHotKeyID(signature: OSType(0x5045454C), id: 1) // 'PEEL'
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), hotKeyID, GetApplicationEventTarget(), 0, &gHotKeyRef)
    }

    private func registerScopedEscape() {
        guard gEscHotKeyRef == nil else { return }
        let escID = EventHotKeyID(signature: OSType(0x5045454C), id: 2)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, escID, GetApplicationEventTarget(), 0, &gEscHotKeyRef)
    }

    private func unregisterScopedEscape() {
        if let esc = gEscHotKeyRef {
            UnregisterEventHotKey(esc)
            gEscHotKeyRef = nil
        }
    }

    private func invokeOnFinderSelection() {
        guard settings.globalHotkeyEnabled else { return }
        if wheelPanel.isVisible {
            cancelOrDismiss()
            return
        }
        let script = """
        tell application "Finder"
            set sel to selection
            set out to {}
            repeat with f in sel
                set end of out to POSIX path of (f as alias)
            end repeat
            return out
        end tell
        """
        var err: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&err)
        var urls: [URL] = []
        if let list = result, list.descriptorType == typeAEList, list.numberOfItems > 0 {
            for i in 1...list.numberOfItems {
                if let p = list.atIndex(i)?.stringValue {
                    urls.append(URL(fileURLWithPath: p))
                }
            }
        }
        summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
        if !urls.isEmpty {
            probeFiles(urls)
        }
    }

    // MARK: - Trigger 3: Global Modifier + Drag Monitors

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
            let count = pb.changeCount
            guard (pb.types ?? []).contains(.fileURL) else { return }

            Task { @MainActor in
                guard let self, count != self.lastDragChangeCount else { return }
                if mode == .convert && !self.settings.shiftConvertEnabled { return }
                if mode == .tools && !self.settings.cmdToolsEnabled { return }
                if mode == .actions && !self.settings.ctrlActionsEnabled { return }
                guard !self.wheelPanel.isVisible else { return }

                if self.dragArmedTimer == nil {
                    let dwell = max(0.04, self.settings.dragDwellMs / 1000.0)
                    self.dragArmedTimer = Timer.scheduledTimer(withTimeInterval: dwell, repeats: false) { _ in
                        Task { @MainActor in
                            self.dragArmedTimer = nil
                            let mouse = NSEvent.mouseLocation
                            let dragPB = NSPasteboard(name: .drag)
                            self.lastDragChangeCount = dragPB.changeCount
                            self.summonWheel(mode: mode, near: mouse, isDrag: true)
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

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.wheelPanel.isVisible else { return event }
            if event.keyCode == 53 {
                self.cancelOrDismiss()
                return nil
            }
            return event
        }

        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.wheelPanel.isVisible else { return }
                if !self.wheelPanel.frame.contains(NSEvent.mouseLocation) {
                    self.cancelOrDismiss()
                }
            }
        }
    }

    private func summonWheel(mode: WheelMode, near mouse: NSPoint, isDrag: Bool) {
        currentMode = mode
        wheelView.isDragSession = isDrag
        wheelView.themeMode = resolveThemeMode()
        wheelView.preset = currentPreset
        refreshWheelItemsForCurrentMode()

        let w = PeelTokens.canvasWidth
        let h = PeelTokens.canvasHeight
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
        registerScopedEscape()
        wheelView.triggerBloom()
    }

    private func dismissWheel() {
        unregisterScopedEscape()
        wheelPanel.orderOut(nil)
        if activeJobID == nil {
            wheelView.visualState = .idle
        }
    }

    private func cancelOrDismiss() {
        shrinkSheet.dismiss()
        if activeJobID != nil {
            ipc.cancel()
            activeJobID = nil
        }
        activeJobWasDestructiveReplaceCandidate = false
        currentURLs = []
        currentSourceFormats = []
        currentTargetFormats = []
        currentTotalBytes = 0
        wheelView.thumbnail = nil
        wheelView.visualState = .idle
        dismissWheel()
    }

    private func browseAndLoadIntoWheel() {
        // Temporarily release scoped Escape so NSOpenPanel's own Esc cancels only the dialog!
        unregisterScopedEscape()
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        let ok = panel.runModal() == .OK
        if ok && !panel.urls.isEmpty {
            summonWheel(mode: currentMode, near: lastAnchor, isDrag: false)
            probeFiles(panel.urls)
        } else if wheelPanel.isVisible {
            registerScopedEscape()
        }
    }

    private func probeFiles(_ urls: [URL]) {
        currentURLs = urls
        wheelView.visualState = .probing
        loadThumbnail(for: urls[0])
        if currentMode == .actions {
            currentTotalBytes = urls.reduce(0) { sum, u in
                sum + ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0)
            }
            refreshWheelItemsForCurrentMode()
            return
        }
        activeProbeID = ipc.probeTargets(paths: urls.map(\.path))
    }

    private func loadThumbnail(for url: URL) {
        wheelView.thumbnail = NSWorkspace.shared.icon(forFile: url.path)
        let req = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 96, height: 96),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateRepresentations(for: req) { [weak self] rep, _, _ in
            guard let img = rep?.nsImage else { return }
            DispatchQueue.main.async { self?.wheelView.thumbnail = img }
        }
    }

    private func execute(item: WheelItem) {
        let paths = currentURLs.map(\.path)
        guard !paths.isEmpty else { return }
        PeelTheme.playSound("Tink", enabled: settings.soundEnabled)

        switch item.actionKind {
        case .group: break
        case .convert(let fmt):
            activeJobWasDestructiveReplaceCandidate = true
            wheelView.visualState = .converting(pct: 2, speed: nil)
            activeJobID = ipc.convert(paths: paths, to: fmt, preset: currentPreset)
        case .shrinkSheet:
            let urls = currentURLs
            let srcFmts = currentSourceFormats
            let anchor = lastAnchor
            unregisterScopedEscape()
            wheelPanel.orderOut(nil)
            shrinkSheet.show(urls: urls, sourceFormats: srcFmts, anchor: anchor, onConfirm: { [weak self] opts in
                guard let self else { return }
                self.summonWheel(mode: .convert, near: anchor, isDrag: false)
                self.activeJobWasDestructiveReplaceCandidate = true
                self.wheelView.visualState = .converting(pct: 2, speed: nil)
                self.activeJobID = self.ipc.shrink(
                    paths: urls.map(\.path),
                    targetPct: opts.targetPct,
                    targetBytes: opts.targetBytes,
                    codec: opts.codec,
                    maxHeight: opts.maxHeight
                )
            }, onCancel: { [weak self] in
                guard let self else { return }
                self.summonWheel(mode: self.currentMode, near: anchor, isDrag: false)
            })
        case .compress(let preset):
            activeJobWasDestructiveReplaceCandidate = true
            wheelView.visualState = .converting(pct: 2, speed: nil)
            activeJobID = ipc.compress(paths: paths, preset: preset)
        case .muteVideo:
            activeJobWasDestructiveReplaceCandidate = false
            wheelView.visualState = .converting(pct: 5, speed: "copy")
            activeJobID = ipc.mute(paths: paths)
        case .trimMedia:
            let src = currentURLs[0]
            unregisterScopedEscape()
            wheelPanel.orderOut(nil)
            let alert = NSAlert()
            alert.messageText = "Trim \(src.lastPathComponent)"
            alert.informativeText = "Enter start and end time in seconds (leave end blank to keep until finish)."
            let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            stack.spacing = 8
            let startF = NSTextField(string: "0")
            startF.placeholderString = "Start (s)"
            let endF = NSTextField(string: "")
            endF.placeholderString = "End (s)"
            stack.addArrangedSubview(startF)
            stack.addArrangedSubview(endF)
            alert.accessoryView = stack
            alert.addButton(withTitle: "Trim")
            alert.addButton(withTitle: "Cancel")
            if runModalActivated(alert) == .alertFirstButtonReturn {
                let st = max(0, Double(startF.stringValue) ?? 0)
                let en = endF.stringValue.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Double(endF.stringValue)
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
                wheelView.visualState = .converting(pct: 5, speed: "trim")
                activeJobID = ipc.trim(path: src.path, startSecs: st, endSecs: en)
            } else {
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
            }
        case .speedVideo:
            let src = currentURLs[0]
            unregisterScopedEscape()
            wheelPanel.orderOut(nil)
            let alert = NSAlert()
            alert.messageText = "Change Speed — \(src.lastPathComponent)"
            alert.informativeText = "Pick a playback speed (audio pitch stays natural):"
            let seg = NSSegmentedControl(labels: ["0.5×", "1.25×", "1.5×", "2×"], trackingMode: .selectOne, target: nil, action: nil)
            seg.selectedSegment = 2
            seg.frame = NSRect(x: 0, y: 0, width: 240, height: 26)
            alert.accessoryView = seg
            alert.addButton(withTitle: "Apply")
            alert.addButton(withTitle: "Cancel")
            if runModalActivated(alert) == .alertFirstButtonReturn {
                let factor = [0.5, 1.25, 1.5, 2.0][max(0, min(3, seg.selectedSegment))]
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
                wheelView.visualState = .converting(pct: 5, speed: "\(factor)×")
                activeJobID = ipc.speed(path: src.path, factor: factor)
            } else {
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
            }
        case .snapshotVideo:
            let src = currentURLs[0]
            wheelView.visualState = .verifying
            activeJobID = ipc.snapshot(path: src.path, atSecs: 0.5)
        case .normalizeAudio:
            let src = currentURLs[0]
            wheelView.visualState = .converting(pct: 10, speed: "LUFS")
            activeJobID = ipc.normalize(path: src.path)
        case .visualizeAudio:
            let src = currentURLs[0]
            wheelView.visualState = .converting(pct: 10, speed: "wave")
            activeJobID = ipc.visualize(path: src.path)
        case .stampPDF:
            let src = currentURLs[0]
            let stem = src.deletingPathExtension().lastPathComponent
            let outURL = uniqueOutputURL(for: src.deletingLastPathComponent().appendingPathComponent("\(stem)-stamped.pdf"))
            unregisterScopedEscape()
            wheelPanel.orderOut(nil)
            let df = DateFormatter()
            df.dateFormat = "d MMM yyyy"
            let alert = NSAlert()
            alert.messageText = "Stamp Watermark — \(src.lastPathComponent)"
            alert.informativeText = "Diagonal stamp applied across every page (original PDF untouched)."
            let tf = NSTextField(string: "FOR KYC ONLY — \(df.string(from: Date()).uppercased())")
            tf.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
            alert.accessoryView = tf
            alert.addButton(withTitle: "Stamp PDF")
            alert.addButton(withTitle: "Cancel")
            if runModalActivated(alert) == .alertFirstButtonReturn {
                let text = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
                wheelView.visualState = .verifying
                DispatchQueue.global(qos: .userInitiated).async {
                    let res = PeelIPCClient.runNativeHelper(args: ["watermark-pdf", "--input", src.path, "--output", outURL.path, "--text", text])
                    DispatchQueue.main.async {
                        self.dismissWheel()
                        if res.code == 0 {
                            self.toast.show(title: outURL.lastPathComponent, subtitle: "Watermark stamped & verified", isSuccess: true, outputPath: outURL.path, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                        } else {
                            self.toast.show(title: "Stamp failed", subtitle: "Original PDF untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                        }
                    }
                }
            } else {
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
            }
        case .lockPDF:
            let src = currentURLs[0]
            let stem = src.deletingPathExtension().lastPathComponent
            let outURL = uniqueOutputURL(for: src.deletingLastPathComponent().appendingPathComponent("\(stem)-locked.pdf"))
            unregisterScopedEscape()
            wheelPanel.orderOut(nil)
            let alert = NSAlert()
            alert.messageText = "Lock PDF — \(src.lastPathComponent)"
            alert.informativeText = "Set a password to protect a new copy (original stays unlocked):"
            let pw = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            alert.accessoryView = pw
            alert.addButton(withTitle: "Lock Copy")
            alert.addButton(withTitle: "Cancel")
            if runModalActivated(alert) == .alertFirstButtonReturn, !pw.stringValue.isEmpty {
                let pass = pw.stringValue
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
                wheelView.visualState = .verifying
                DispatchQueue.global(qos: .userInitiated).async {
                    let res = PeelIPCClient.runNativeHelper(args: ["lock-pdf", "--input", src.path, "--output", outURL.path, "--password", pass])
                    DispatchQueue.main.async {
                        self.dismissWheel()
                        if res.code == 0 {
                            self.toast.show(title: outURL.lastPathComponent, subtitle: "Password protected & verified", isSuccess: true, outputPath: outURL.path, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                        } else {
                            self.toast.show(title: "Lock failed", subtitle: "Original PDF untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                        }
                    }
                }
            } else {
                summonWheel(mode: .tools, near: lastAnchor, isDrag: false)
            }
        case .pdfToImages:
            let src = currentURLs[0]
            let outDir = uniqueOutputURL(for: src.deletingLastPathComponent().appendingPathComponent("\(src.deletingPathExtension().lastPathComponent)-images"))
            wheelView.visualState = .verifying
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["pdf-to-images", "--input", src.path, "--output-dir", outDir.path, "--format", "png"])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0 {
                        self.toast.show(title: outDir.lastPathComponent, subtitle: "PDF pages saved as PNGs", isSuccess: true, outputPath: outDir.path, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "Export failed", subtitle: "Original PDF untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                    }
                }
            }
        case .extractArchive:
            activeJobWasDestructiveReplaceCandidate = false
            wheelView.visualState = .verifying
            activeJobID = ipc.extract(paths: paths)
        case .subtitleTxt:
            activeJobWasDestructiveReplaceCandidate = false
            wheelView.visualState = .verifying
            activeJobID = ipc.subtitleTxt(paths: paths)
        case .stripMetadata:
            activeJobWasDestructiveReplaceCandidate = false
            wheelView.visualState = .verifying
            activeJobID = ipc.stripMetadata(paths: paths)
        case .makeArchive(let fmt):
            activeJobWasDestructiveReplaceCandidate = false
            wheelView.visualState = .verifying
            activeJobID = ipc.archiveCreate(paths: paths, to: fmt)
        case .mergePDF:
            let urls = currentURLs
            let outURL = uniqueOutputURL(for: urls[0].deletingLastPathComponent().appendingPathComponent("Merged.pdf"))
            wheelView.visualState = .verifying
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["merge-pdfs", "--inputs"] + urls.map(\.path) + ["--output", outURL.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0 {
                        self.toast.show(title: outURL.lastPathComponent, subtitle: "PDFs merged & verified", isSuccess: true, outputPath: outURL.path, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "PDF merge failed", subtitle: "Original PDFs untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                    }
                }
            }
        case .splitPDF:
            let src = currentURLs[0]
            let outDir = uniqueOutputURL(for: src.deletingLastPathComponent().appendingPathComponent("\(src.deletingPathExtension().lastPathComponent)-pages"))
            wheelView.visualState = .verifying
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["split-pdf", "--input", src.path, "--output-dir", outDir.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0 {
                        self.toast.show(title: outDir.lastPathComponent, subtitle: "Split into verified pages", isSuccess: true, outputPath: outDir.path, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "PDF split failed", subtitle: "Original PDF untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                    }
                }
            }
        case .removeBG:
            let src = currentURLs[0]
            let stem = src.deletingPathExtension().lastPathComponent
            let outURL = uniqueOutputURL(for: src.deletingLastPathComponent().appendingPathComponent("\(stem)-nobg.png"))
            wheelView.visualState = .verifying
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["remove-bg", "--input", src.path, "--output", outURL.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0 {
                        self.toast.show(title: outURL.lastPathComponent, subtitle: "Background peeled (transparent PNG)", isSuccess: true, outputPath: outURL.path, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "Remove BG failed", subtitle: "Original untouched", isSuccess: false, outputPath: nil, errorDetail: res.stderr, anchor: self.lastAnchor)
                    }
                }
            }
        case .ocrText:
            let src = currentURLs[0]
            wheelView.visualState = .verifying
            DispatchQueue.global(qos: .userInitiated).async {
                let res = PeelIPCClient.runNativeHelper(args: ["ocr", "--input", src.path])
                DispatchQueue.main.async {
                    self.dismissWheel()
                    if res.code == 0,
                       let data = res.stdout.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let text = obj["text"] as? String,
                       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        let lines = text.components(separatedBy: .newlines).count
                        self.toast.show(title: "Text Copied (OCR)", subtitle: "\(lines) line(s) extracted offline", isSuccess: true, outputPath: nil, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "No Text Found", subtitle: "Try a clearer scan or photo", isSuccess: false, outputPath: nil, anchor: self.lastAnchor)
                    }
                }
            }
        case .readQR:
            let src = currentURLs[0]
            wheelView.visualState = .verifying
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
                        self.toast.show(title: "QR Copied", subtitle: first, isSuccess: true, outputPath: nil, duration: self.settings.toastDurationSecs, anchor: self.lastAnchor)
                    } else {
                        self.toast.show(title: "No QR Code Found", subtitle: "Nothing detected in image", isSuccess: false, outputPath: nil, anchor: self.lastAnchor)
                    }
                }
            }
        case .airdrop:
            dismissWheel()
            if let svc = NSSharingService(named: .sendViaAirDrop) { svc.perform(withItems: currentURLs) }
        case .shelf:
            let urls = currentURLs
            dismissWheel()
            floatShelf.add(urls: urls)
        case .copyFiles:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects(currentURLs as [NSURL])
            let count = currentURLs.count
            dismissWheel()
            toast.show(title: count == 1 ? "File Copied" : "\(count) Files Copied", subtitle: "Ready to paste in Finder", isSuccess: true, outputPath: nil, duration: settings.toastDurationSecs, anchor: lastAnchor)
        case .moveFiles:
            let urls = currentURLs
            unregisterScopedEscape()
            wheelPanel.orderOut(nil)
            let picker = NSOpenPanel()
            picker.canChooseDirectories = true
            picker.canChooseFiles = false
            picker.prompt = "Move Here"
            NSApp.activate(ignoringOtherApps: true)
            if picker.runModal() == .OK, let dest = picker.url {
                var moved = 0
                var failed = 0
                for u in urls {
                    let target = uniqueOutputURL(for: dest.appendingPathComponent(u.lastPathComponent))
                    if (try? FileManager.default.moveItem(at: u, to: target)) != nil {
                        moved += 1
                    } else {
                        failed += 1
                    }
                }
                dismissWheel()
                let sub = failed > 0 ? "\(dest.lastPathComponent) (\(failed) failed)" : dest.lastPathComponent
                toast.show(title: "Moved \(moved) file(s)", subtitle: sub, isSuccess: moved > 0, outputPath: dest.path, duration: settings.toastDurationSecs, anchor: lastAnchor)
            } else {
                summonWheel(mode: currentMode, near: lastAnchor, isDrag: false)
            }
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
            dismissWheel()
            toast.show(title: "Path Copied", subtitle: paths[0], isSuccess: true, outputPath: nil, duration: settings.toastDurationSecs, anchor: lastAnchor)
        case .openTerminal:
            let dir = currentURLs[0].deletingLastPathComponent()
            let appMap: [String: String] = [
                "Terminal": "/System/Applications/Utilities/Terminal.app",
                "iTerm":    "/Applications/iTerm.app",
                "Ghostty":  "/Applications/Ghostty.app",
                "Warp":     "/Applications/Warp.app",
                "Kitty":    "/Applications/kitty.app",
            ]
            let chosen = appMap[settings.terminalApp] ?? "/System/Applications/Utilities/Terminal.app"
            let appPath = FileManager.default.fileExists(atPath: chosen) ? chosen : "/System/Applications/Utilities/Terminal.app"
            NSWorkspace.shared.open([dir], withApplicationAt: URL(fileURLWithPath: appPath), configuration: NSWorkspace.OpenConfiguration())
            dismissWheel()
        }
    }

    private func uniqueOutputURL(for proposed: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: proposed.path) { return proposed }
        let dir = proposed.deletingLastPathComponent()
        let ext = proposed.pathExtension
        let stem = proposed.deletingPathExtension().lastPathComponent
        var idx = 2
        while idx < 10_000 {
            let name = ext.isEmpty ? "\(stem) (\(idx))" : "\(stem) (\(idx)).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            idx += 1
        }
        return proposed
    }

    private func runModalActivated(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    // MARK: - Control Center Actions

    @objc private func peelClipboardAction() {
        popover?.performClose(nil)
        let pb = NSPasteboard.general
        // First check if user copied file URL(s) in Finder
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
            probeFiles(urls)
            return
        }
        // Otherwise check if clipboard has an image/screenshot!
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("peel-clipboard", isDirectory: true)
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let outURL = tmpDir.appendingPathComponent("Clipboard-\(Int(Date().timeIntervalSince1970)).png")
            if (try? png.write(to: outURL)) != nil {
                summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
                probeFiles([outURL])
                return
            }
        }
        toast.show(title: "Clipboard Empty", subtitle: "Copy an image, screenshot, or file first", isSuccess: false, outputPath: nil, anchor: NSEvent.mouseLocation)
    }

    @objc private func openWheelFromMenu() {
        popover?.performClose(nil)
        currentURLs = []
        currentSourceFormats = []
        currentTargetFormats = []
        currentTotalBytes = 0
        wheelView.thumbnail = nil
        summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
    }

    @objc private func pickFilesAction() {
        popover?.performClose(nil)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK && !panel.urls.isEmpty {
            summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
            probeFiles(panel.urls)
        }
    }

    @objc private func openTutorial() {
        popover?.performClose(nil)
        if tutorialWC == nil {
            tutorialWC = PeelTutorialWindowController { [weak self] in
                guard let self = self else { return }
                self.summonWheel(mode: .convert, near: NSEvent.mouseLocation, isDrag: false)
            }
        }
        tutorialWC?.showTutorial(resetToFirst: true)
    }

    @objc private func openSettings() {
        popover?.performClose(nil)
        if settingsWC == nil {
            settingsWC = SettingsWindowController(doctorChecks: doctorChecks) { [weak self] in
                self?.shutDownAndQuit()
            }
        } else {
            settingsWC?.updateDoctor(doctorChecks)
        }
        settingsWC?.showWindow(nil)
        settingsWC?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func shutDownAndQuit() {
        popover?.performClose(nil)
        floatShelf.dismiss()
        shrinkSheet.dismiss()
        dismissWheel()
        toast.dismiss()
        if let hk = gHotKeyRef { UnregisterEventHotKey(hk) }
        unregisterScopedEscape()
        let client = self.ipc
        DispatchQueue.global(qos: .userInitiated).async {
            client.shutdownAndWait()
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

// MARK: - Headless 2× Retina Preview Renderer (`PeelApp --render-v2-previews <outDir>`)

@MainActor
private func renderV2Previews(to outDir: String) {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

    let specs: [(name: String, dark: Bool, mode: WheelMode, items: [WheelItem], label: String, sub: String, hoverID: String?, expanded: String?, state: WheelVisualState)] = [
        (
            "wheel-light-convert.png", false, .convert,
            PeelTheme.buildConvertItems(formats: ["png", "webp", "gif", "jpg", "tiff", "bmp", "pdf"], sourceFormats: ["heic"]),
            "sunset.heic", "4.2 MB", "fmt:webp", nil, .ready
        ),
        (
            "wheel-dark-tools.png", true, .tools,
            PeelTheme.buildToolsItems(urls: [URL(fileURLWithPath: "/tmp/photo.png")], sourceFormats: ["png"]),
            "photo.png", "3.8 MB", "tool:shrinksheet", nil, .ready
        ),
        (
            "wheel-empty-drop.png", false, .convert,
            [], "Drop files", "or click to browse", nil, nil, .idle
        ),
        (
            "wheel-actions.png", false, .actions,
            PeelTheme.buildActionItems(), "contract.pdf", "1.4 MB", "act:shelf", nil, .ready
        ),
        (
            "wheel-video-fan.png", true, .convert,
            PeelTheme.buildConvertItems(
                formats: ["h265", "webm", "av1", "mov", "mkv", "avi", "wmv", "m4v", "flv", "ts", "3gp", "gif", "mp3", "m4a", "wav", "flac", "ogg", "opus"],
                pinned: ["h265", "webm", "av1", "mov", "mkv"],
                sourceFormats: ["mp4"]
            ),
            "clip.mp4", "84 MB", "fmt:flac", "group:audio", .ready
        ),
        (
            "wheel-progress.png", true, .convert,
            [], "clip.mp4", "84 MB", nil, nil, .converting(pct: 64, speed: "3.4×")
        ),
    ]

    for spec in specs {
        let size = NSSize(width: PeelTokens.canvasWidth, height: PeelTokens.canvasHeight)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * 2),
            pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        let gc = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = gc
        let ctx = gc.cgContext

        // Soft synthetic desktop gradient backdrop so glass refraction reads honestly
        let cs = CGColorSpaceCreateDeviceRGB()
        let bgColors: [CGColor] = spec.dark
            ? [NSColor(srgbRed: 0.14, green: 0.11, blue: 0.24, alpha: 1).cgColor,
               NSColor(srgbRed: 0.06, green: 0.09, blue: 0.17, alpha: 1).cgColor]
            : [NSColor(srgbRed: 0.96, green: 0.87, blue: 0.77, alpha: 1).cgColor,
               NSColor(srgbRed: 0.70, green: 0.80, blue: 0.93, alpha: 1).cgColor]
        if let g = CGGradient(colorsSpace: cs, colors: bgColors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        }

        let wv = PeelWheelView(frame: NSRect(origin: .zero, size: size))
        wv.themeMode = spec.dark ? .obsidianDark : .lightFrosted
        wv.mode = spec.mode
        wv.primaryItems = spec.items
        wv.sourceLabel = spec.label
        wv.sourceSublabel = spec.sub
        wv.visualState = spec.state
        wv.isDragSession = false
        wv.setPreviewState(hoverID: spec.hoverID, expandedGroup: spec.expanded)
        wv.displayIgnoringOpacity(wv.bounds, in: gc)

        NSGraphicsContext.restoreGraphicsState()
        if let png = rep.representation(using: .png, properties: [:]) {
            let outURL = URL(fileURLWithPath: outDir).appendingPathComponent(spec.name)
            try? png.write(to: outURL)
        }
    }
}

@main
enum PeelMain {
    static func main() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--render-v2-previews"), idx + 1 < args.count {
            let outDir = args[idx + 1]
            MainActor.assumeIsolated {
                _ = NSApplication.shared
                renderV2Previews(to: outDir)
            }
            return
        }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}
