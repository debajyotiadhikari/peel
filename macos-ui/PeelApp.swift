import AppKit
import ApplicationServices
import Carbon.HIToolbox
import QuickLookThumbnailing

// MARK: - Floating Glass Toast Pill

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
        let height: CGFloat = errorDetail == nil ? 62 : 88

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
        bg.material = .popover
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        bg.layer?.borderWidth = 0.75
        bg.layer?.borderColor = (isSuccess ? PeelTheme.successColor : PeelTheme.errorColor).withAlphaComponent(0.55).cgColor

        let icon = NSImageView(frame: NSRect(x: 14, y: height - 42, width: 22, height: 22))
        icon.image = NSImage(systemSymbolName: isSuccess ? "checkmark.seal.fill" : "exclamationmark.triangle.fill", accessibilityDescription: nil)
        icon.contentTintColor = isSuccess ? PeelTheme.successColor : PeelTheme.errorColor

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.lineBreakMode = .byTruncatingMiddle
        titleLbl.frame = NSRect(x: 44, y: height - 27, width: 215, height: 18)

        let subLbl = NSTextField(labelWithString: subtitle)
        subLbl.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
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
            showBtn.frame = NSRect(x: width - 74, y: height - 38, width: 58, height: 24)
            bg.addSubview(showBtn)
        } else if let err = errorDetail, !err.isEmpty {
            let errLbl = NSTextField(wrappingLabelWithString: err)
            errLbl.font = .monospacedSystemFont(ofSize: 9.5, weight: .regular)
            errLbl.textColor = PeelTheme.errorColor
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

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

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

// MARK: - AppDelegate (Silent Background Daemon + 4 Native Triggers)

private var gHotKeyRef: EventHotKeyRef?
private var gHotKeyHandler: (() -> Void)?

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let ipc = PeelIPCClient()
    private let toast = ToastPanelController()
    private let shrinkSheet = ShrinkSheetController()
    private let settings = PeelSettings.shared

    private var statusItem: NSStatusItem!
    private var wheelPanel: NSPanel!
    private var wheelView: PeelWheelView!
    private var popover: NSPopover?
    private var settingsWC: SettingsWindowController?

    private var currentURLs: [URL] = []
    private var currentSourceFormats: [String] = []
    private var currentMode: WheelMode = .convert
    private var currentPreset: PeelPreset = .balanced
    private var recentReceipts: [PeelReceiptItem] = []
    private var doctorChecks: [DoctorCheckItem] = []
    private var lastAnchor: NSPoint = .zero
    private var activeJobID: UInt64?
    private var activeProbeID: UInt64?
    private var lastDragChangeCount: Int = NSPasteboard(name: .drag).changeCount
    private var dragMonitor: Any?
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var localKeyMonitor: Any?
    private var clickOutsideMonitor: Any?
    private var mouseUpMonitor: Any?
    private var dragArmedTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let icon = NSImage(named: "AppIcon") {
            NSApp.applicationIconImage = icon
        }

        // Register macOS NSServices provider for Finder Right-Click -> Quick Actions / Services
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

        // Silent launch: ZERO popup windows, ZERO file pickers!
        // Peel sits quietly in the menu bar (~0.0% CPU) until summoned.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            self.ipc.doctor()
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

    private func wireIPC() {
        ipc.onTargets = { [weak self] id, srcFormats, formats, totalBytes in
            guard let self, self.activeProbeID == nil || self.activeProbeID == id else { return }
            self.activeProbeID = nil
            self.currentSourceFormats = srcFormats
            if self.currentMode == .convert {
                let pinned = self.pinnedForSource(srcFormats.first ?? "")
                self.wheelView.primaryItems = PeelTheme.buildConvertItems(
                    formats: formats,
                    pinned: pinned,
                    sourceFormats: srcFormats,
                    fileCount: self.currentURLs.count
                )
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
            if self.recentReceipts.count > 10 { self.recentReceipts = Array(self.recentReceipts.prefix(10)) }

            let first = items.first
            let name = first.map { URL(fileURLWithPath: $0.receipt.output).lastPathComponent } ?? "Saved"
            let savings = first.map { PeelTheme.relativeSavings($0.savings_pct) } ?? "verified"
            self.wheelView.visualState = .success(label: "DONE", detail: savings)
            PeelTheme.playSound("Pop", enabled: self.settings.soundEnabled)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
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
            // Ignore stale failures from previously cancelled jobs
            if let active = self.activeJobID, id != 0 && id != active { return }
            self.activeJobID = nil
            self.wheelView.visualState = .failed(message: detail)
            PeelTheme.playSound("Basso", enabled: self.settings.soundEnabled)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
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
        let w: CGFloat = 500
        let h: CGFloat = 524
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

            // Allow dropping files directly onto the menu bar icon!
            let dropOverlay = StatusItemDropView(frame: button.bounds)
            dropOverlay.autoresizingMask = [.width, .height]
            dropOverlay.onDropFiles = { [weak self] urls in
                guard let self else { return }
                let mouse = NSEvent.mouseLocation
                self.summonWheel(mode: .convert, near: NSPoint(x: mouse.x, y: mouse.y - 260))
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

        // Header
        let title = NSTextField(labelWithString: "Peel")
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.frame = NSRect(x: 16, y: 262, width: 100, height: 22)
        root.addSubview(title)

        let statusDot = NSTextField(labelWithString: "● Ready")
        statusDot.font = .systemFont(ofSize: 10.5, weight: .medium)
        statusDot.textColor = PeelTheme.successColor
        statusDot.frame = NSRect(x: 60, y: 264, width: 80, height: 16)
        root.addSubview(statusDot)

        let gearBtn = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")!, target: self, action: #selector(openSettings))
        gearBtn.isBordered = false
        gearBtn.frame = NSRect(x: 256, y: 260, width: 26, height: 24)
        root.addSubview(gearBtn)

        // Explicit Quick Actions (never triggered automatically!)
        let convertBtn = NSButton(title: "Convert Files…", target: self, action: #selector(pickFilesAction))
        convertBtn.bezelStyle = .rounded
        convertBtn.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        convertBtn.imagePosition = .imageLeading
        convertBtn.frame = NSRect(x: 14, y: 222, width: 132, height: 28)
        root.addSubview(convertBtn)

        let wheelBtn = NSButton(title: "Show Drop Wheel", target: self, action: #selector(openWheelFromMenu))
        wheelBtn.bezelStyle = .rounded
        wheelBtn.frame = NSRect(x: 152, y: 222, width: 130, height: 28)
        root.addSubview(wheelBtn)

        // Trigger guide strip
        let hint = NSTextField(wrappingLabelWithString: "Right-click any file in Finder → Quick Actions\nPress ⌃⌥Space on Finder selection\nHold Shift / Cmd / Ctrl while dragging")
        hint.font = .systemFont(ofSize: 10.5)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 16, y: 162, width: 264, height: 48)
        root.addSubview(hint)

        let sep1 = NSBox(frame: NSRect(x: 14, y: 152, width: 268, height: 1))
        sep1.boxType = .separator
        root.addSubview(sep1)

        // Recent verified conversions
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

        // Footer: Settings + Shut Down
        let prefBtn = NSButton(title: "Settings…", target: self, action: #selector(openSettings))
        prefBtn.bezelStyle = .rounded
        prefBtn.controlSize = .small
        prefBtn.frame = NSRect(x: 14, y: 14, width: 94, height: 26)
        root.addSubview(prefBtn)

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
        summonWheel(mode: .convert, near: NSEvent.mouseLocation)
        probeFiles(urls)
    }

    @objc func peelCompressService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        currentURLs = urls
        lastAnchor = NSEvent.mouseLocation
        activeJobID = ipc.compress(paths: urls.map(\.path), preset: .compact)
    }

    @objc func peelStripMetadataService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        currentURLs = urls
        lastAnchor = NSEvent.mouseLocation
        activeJobID = ipc.stripMetadata(paths: urls.map(\.path))
    }

    @objc func peelArchiveZipService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return }
        currentURLs = urls
        lastAnchor = NSEvent.mouseLocation
        activeJobID = ipc.archiveCreate(paths: urls.map(\.path), to: "zip")
    }

    // MARK: - Trigger 2: Carbon Global Hotkey (`⌃⌥Space` on Finder Selection)

    private func registerGlobalHotkey() {
        gHotKeyHandler = { [weak self] in
            Task { @MainActor in
                self?.invokeOnFinderSelection()
            }
        }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            gHotKeyHandler?()
            return noErr
        }, 1, &eventType, nil, nil)

        let hotKeyID = EventHotKeyID(signature: OSType(0x5045454C), id: 1) // 'PEEL'
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), hotKeyID, GetApplicationEventTarget(), 0, &gHotKeyRef)
    }

    private func invokeOnFinderSelection() {
        guard settings.globalHotkeyEnabled else { return }
        // Instant toggle: pressing ⌃⌥Space again while open hides the wheel immediately!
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
        let appleScript = NSAppleScript(source: script)
        let result = appleScript?.executeAndReturnError(&err)
        var urls: [URL] = []
        if let list = result, list.descriptorType == typeAEList, list.numberOfItems > 0 {
            for i in 1...list.numberOfItems {
                if let p = list.atIndex(i)?.stringValue {
                    urls.append(URL(fileURLWithPath: p))
                }
            }
        }
        summonWheel(mode: .convert, near: NSEvent.mouseLocation)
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
                guard let self else { return }
                // Only summon for a genuinely NEW drag session (never stale drag pasteboard on text select!)
                guard count != self.lastDragChangeCount else { return }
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

        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option else { return }
            Task { @MainActor in
                guard let self, self.wheelPanel.isVisible else { return }
                self.currentPreset = self.currentPreset.next()
                self.wheelView.preset = self.currentPreset
            }
        }

        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            Task { @MainActor in
                guard let self, self.wheelPanel.isVisible else { return }
                if event.keyCode == 53 { // Esc
                    self.cancelOrDismiss()
                }
            }
        }

        // Local Esc monitor so dismissing works even when Peel itself is focused!
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.wheelPanel.isVisible else { return event }
            if event.keyCode == 53 {
                self.cancelOrDismiss()
                return nil
            }
            return event
        }

        // Click anywhere outside the wheel to dismiss immediately!
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.wheelPanel.isVisible else { return }
                if !self.wheelPanel.frame.contains(NSEvent.mouseLocation) {
                    self.cancelOrDismiss()
                }
            }
        }
    }

    private func summonWheel(mode: WheelMode, near mouse: NSPoint) {
        currentMode = mode
        wheelView.mode = mode
        wheelView.themeMode = resolveThemeMode()
        wheelView.preset = currentPreset

        if mode == .actions {
            wheelView.primaryItems = PeelTheme.buildActionItems()
            wheelView.sourceLabel = "ACTIONS"
            wheelView.sourceSublabel = "drop to run"
            wheelView.visualState = .ready
        } else if mode == .convert && currentURLs.isEmpty {
            wheelView.primaryItems = []
            wheelView.sourceLabel = "DROP FILE"
            wheelView.sourceSublabel = "or right-click"
            wheelView.visualState = .idle
        }

        let w: CGFloat = 500
        let h: CGFloat = 524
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
        wheelView.visualState = .idle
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
        activeProbeID = ipc.probeTargets(paths: urls.map(\.path))
    }

    private func loadThumbnail(for url: URL) {
        // Show instant Finder icon immediately, then upgrade to crisp QuickLook thumbnail!
        wheelView.thumbnail = NSWorkspace.shared.icon(forFile: url.path)
        let req = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 120, height: 120),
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
            wheelView.visualState = .converting(pct: 2, speed: nil)
            activeJobID = ipc.convert(paths: paths, to: fmt, preset: currentPreset)
        case .shrinkSheet:
            let urls = currentURLs
            let srcFmts = currentSourceFormats
            let anchor = lastAnchor
            dismissWheel()
            shrinkSheet.show(urls: urls, sourceFormats: srcFmts, anchor: anchor) { [weak self] opts in
                guard let self else { return }
                self.summonWheel(mode: .convert, near: anchor)
                self.wheelView.visualState = .converting(pct: 2, speed: nil)
                self.activeJobID = self.ipc.shrink(
                    paths: urls.map(\.path),
                    targetPct: opts.targetPct,
                    codec: opts.codec,
                    maxHeight: opts.maxHeight
                )
            }
        case .compress(let preset):
            wheelView.visualState = .converting(pct: 2, speed: nil)
            activeJobID = ipc.compress(paths: paths, preset: preset)
        case .stripMetadata:
            wheelView.visualState = .verifying
            activeJobID = ipc.stripMetadata(paths: paths)
        case .makeArchive(let fmt):
            wheelView.visualState = .verifying
            activeJobID = ipc.archiveCreate(paths: paths, to: fmt)
        case .mergePDF:
            let urls = currentURLs
            let outURL = urls[0].deletingLastPathComponent().appendingPathComponent("Merged.pdf")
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
            let outDir = src.deletingLastPathComponent().appendingPathComponent("\(src.deletingPathExtension().lastPathComponent)-pages")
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
            dismissWheel()
            NSWorkspace.shared.activateFileViewerSelecting(currentURLs)
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
            dismissWheel()
            toast.show(title: "Path Copied", subtitle: paths[0], isSuccess: true, outputPath: nil, duration: settings.toastDurationSecs, anchor: lastAnchor)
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
        dismissWheel()
        toast.dismiss()
        if let hk = gHotKeyRef { UnregisterEventHotKey(hk) }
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
