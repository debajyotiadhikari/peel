import AppKit
import Foundation

// MARK: - Models

struct PeelError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct ConversionReceipt: Decodable {
    let source: String
    let output: String
    let source_format: String
    let target_format: String
    let engine: String
    let output_bytes: Int
    let verified: Bool
}

// MARK: - CLI Bridge

enum PeelBridge {
    static func resolveBinary() -> URL {
        // 1. Inside Peel.app/Contents/MacOS/peel (self-contained bundle)
        let bundled = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/peel")
        if FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        // 2. Repo dev build fallback
        let repoDev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("target/release/peel")
        if FileManager.default.isExecutableFile(atPath: repoDev.path) {
            return repoDev
        }
        // 3. Common install paths
        for path in [
            "/opt/homebrew/bin/peel",
            "/usr/local/bin/peel",
            NSHomeDirectory() + "/Documents/peel/target/release/peel",
        ] {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return URL(fileURLWithPath: "/usr/bin/env")
    }

    private static func makeEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = extra + ":" + (env["PATH"] ?? "")
        return env
    }

    static func runSync(
        args: [String],
        register: ((Process) -> Void)? = nil
    ) -> (code: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = resolveBinary()
        proc.arguments = args
        proc.environment = makeEnv()

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            register?(proc)
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            proc.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }

    static func fetchTargets(for urls: [URL]) -> Result<[String], PeelError> {
        let args = ["targets"] + urls.map(\.path) + ["--json"]
        let res = runSync(args: args)
        guard res.code == 0 else {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(PeelError(message: msg.isEmpty ? "Unsupported or corrupt file" : msg))
        }
        guard let data = res.stdout.data(using: .utf8),
              let targets = try? JSONDecoder().decode([String].self, from: data)
        else {
            return .failure(PeelError(message: "Failed to parse target list from peel"))
        }
        return .success(targets)
    }

    static func convert(
        urls: [URL],
        to format: String,
        register: ((Process) -> Void)? = nil
    ) -> Result<[ConversionReceipt], PeelError> {
        let args = ["convert"] + urls.map(\.path) + ["--to", format, "--json"]
        let res = runSync(args: args, register: register)
        guard res.code == 0 else {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(PeelError(message: msg.isEmpty ? "Conversion failed" : msg))
        }
        guard let data = res.stdout.data(using: .utf8),
              let receipts = try? JSONDecoder().decode([ConversionReceipt].self, from: data)
        else {
            return .failure(PeelError(message: "Conversion succeeded but receipt parsing failed"))
        }
        return .success(receipts)
    }

    static func shutdown(directories: [String]) {
        for dir in Set(directories) {
            _ = runSync(args: ["shutdown", "--dir", dir])
        }
    }
}

// MARK: - Radial Wheel NSView (supports direct Finder drag-and-drop)

final class RadialWheelNSView: NSView {
    var targets: [String] = [] { didSet { needsDisplay = true } }
    var isDragTargeted = false { didSet { needsDisplay = true } }
    var isBusy = false { didSet { needsDisplay = true } }
    var onSelectFormat: ((String) -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    private var hoveredIndex: Int? { didSet { needsDisplay = true } }
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 16
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func wheelMetrics() -> (center: NSPoint, inner: CGFloat, outer: CGFloat) {
        let size = min(bounds.width, bounds.height)
        return (
            center: NSPoint(x: bounds.midX, y: bounds.midY),
            inner: size * 0.19,
            outer: size * 0.45
        )
    }

    private func indexAt(point: NSPoint) -> Int? {
        guard !targets.isEmpty else { return nil }
        let m = wheelMetrics()
        let dx = point.x - m.center.x
        let dy = point.y - m.center.y
        let dist = hypot(dx, dy)
        guard dist >= m.inner && dist <= m.outer + 8 else { return nil }

        // Angle clockwise from top (12 o'clock)
        var angle = atan2(dx, dy)
        if angle < 0 { angle += 2 * .pi }
        let step = (2 * .pi) / Double(targets.count)
        let idx = Int(floor(angle / step))
        return max(0, min(targets.count - 1, idx))
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        hoveredIndex = isBusy ? nil : indexAt(point: pt)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard !isBusy else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if let idx = indexAt(point: pt) {
            onSelectFormat?(targets[idx])
        }
    }

    // Drag & Drop
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDragTargeted = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragTargeted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragTargeted = false
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }
        onDropFiles?(urls)
        return true
    }

    // Drawing
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Background card
        let bgPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 16, yRadius: 16)
        (isDragTargeted ? NSColor.systemOrange.withAlphaComponent(0.14) : NSColor.controlBackgroundColor)
            .setFill()
        bgPath.fill()
        (isDragTargeted ? NSColor.systemOrange : NSColor.separatorColor.withAlphaComponent(0.45))
            .setStroke()
        bgPath.lineWidth = isDragTargeted ? 2 : 1
        bgPath.stroke()

        let m = wheelMetrics()

        if targets.isEmpty {
            let circleRect = NSRect(
                x: m.center.x - m.outer,
                y: m.center.y - m.outer,
                width: m.outer * 2,
                height: m.outer * 2
            )
            let ring = NSBezierPath(ovalIn: circleRect)
            ring.setLineDash([7, 7], count: 2, phase: 0)
            ring.lineWidth = 2
            NSColor.tertiaryLabelColor.setStroke()
            ring.stroke()
        } else {
            let count = targets.count
            let stepDeg = 360.0 / Double(count)
            let gapDeg = min(2.4, stepDeg * 0.08)

            for (idx, format) in targets.enumerated() {
                let isHover = hoveredIndex == idx
                let startDeg = 90.0 - Double(idx) * stepDeg - gapDeg / 2.0
                let endDeg = 90.0 - Double(idx + 1) * stepDeg + gapDeg / 2.0
                let outerR = isHover ? m.outer + 5 : m.outer

                let wedge = NSBezierPath()
                wedge.appendArc(
                    withCenter: m.center,
                    radius: outerR,
                    startAngle: startDeg,
                    endAngle: endDeg,
                    clockwise: true
                )
                wedge.appendArc(
                    withCenter: m.center,
                    radius: m.inner,
                    startAngle: endDeg,
                    endAngle: startDeg,
                    clockwise: false
                )
                wedge.close()

                (isHover ? NSColor.systemOrange : NSColor.systemOrange.withAlphaComponent(0.18))
                    .setFill()
                wedge.fill()
                NSColor.systemOrange.withAlphaComponent(0.55).setStroke()
                wedge.lineWidth = 1
                wedge.stroke()

                // Label
                let midRad = ((startDeg + endDeg) / 2.0) * .pi / 180.0
                let labelR = (m.inner + outerR) / 2.0
                let labelStr = format.uppercased() as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: count > 10 ? 10 : 12, weight: .bold),
                    .foregroundColor: isHover ? NSColor.white : NSColor.labelColor,
                ]
                let size = labelStr.size(withAttributes: attrs)
                let pt = NSPoint(
                    x: m.center.x + CGFloat(cos(midRad)) * labelR - size.width / 2,
                    y: m.center.y + CGFloat(sin(midRad)) * labelR - size.height / 2
                )
                labelStr.draw(at: pt, withAttributes: attrs)
            }
        }

        // Center hub
        let hubR = m.inner * 0.92
        let hubRect = NSRect(x: m.center.x - hubR, y: m.center.y - hubR, width: hubR * 2, height: hubR * 2)
        let hub = NSBezierPath(ovalIn: hubRect)
        NSColor.windowBackgroundColor.setFill()
        hub.fill()
        NSColor.systemOrange.withAlphaComponent(0.55).setStroke()
        hub.lineWidth = 1.5
        hub.stroke()

        let hubText: String
        if isBusy {
            hubText = "..."
        } else if targets.isEmpty {
            hubText = "DROP"
        } else if let idx = hoveredIndex {
            hubText = targets[idx].uppercased()
        } else {
            hubText = "PICK"
        }

        let hubAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .heavy),
            .foregroundColor: NSColor.systemOrange,
        ]
        let nsHub = hubText as NSString
        let hubSize = nsHub.size(withAttributes: hubAttrs)
        nsHub.draw(
            at: NSPoint(x: m.center.x - hubSize.width / 2, y: m.center.y - hubSize.height / 2),
            withAttributes: hubAttrs
        )
    }
}

// MARK: - AppDelegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: NSPanel!
    private var wheelView: RadialWheelNSView!
    private var statusLabel: NSTextField!
    private var revealButton: NSButton!
    private var clearButton: NSButton!
    private var dragMonitor: Any?

    private var droppedURLs: [URL] = []
    private var lastOutputPath: String?
    private var touchedDirectories: Set<String> = []
    private var activeProcesses: [Process] = []
    private var isShiftWheelEnabled = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildPanel()
        buildStatusItem()
        installShiftDragMonitor()
    }

    private func buildPanel() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 410, height: 470),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Peel"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 410, height: 470))

        // Header
        let titleLabel = NSTextField(labelWithString: "Peel")
        titleLabel.font = NSFont.systemFont(ofSize: 18, weight: .bold)
        titleLabel.frame = NSRect(x: 18, y: 422, width: 120, height: 24)

        let subtitleLabel = NSTextField(labelWithString: "100% local • verified conversions")
        subtitleLabel.font = NSFont.systemFont(ofSize: 11)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.frame = NSRect(x: 18, y: 405, width: 210, height: 16)

        clearButton = NSButton(title: "Clear", target: self, action: #selector(clearAction))
        clearButton.bezelStyle = .rounded
        clearButton.controlSize = .small
        clearButton.frame = NSRect(x: 240, y: 416, width: 58, height: 24)
        clearButton.isHidden = true

        let shutDownButton = NSButton(title: "Shut Down", target: self, action: #selector(shutDown))
        shutDownButton.bezelStyle = .rounded
        shutDownButton.controlSize = .small
        shutDownButton.contentTintColor = .systemRed
        shutDownButton.frame = NSRect(x: 304, y: 416, width: 90, height: 24)

        // Radial wheel drop zone
        wheelView = RadialWheelNSView(frame: NSRect(x: 16, y: 98, width: 378, height: 294))
        wheelView.onDropFiles = { [weak self] urls in
            self?.loadFiles(urls)
        }
        wheelView.onSelectFormat = { [weak self] format in
            self?.convert(to: format)
        }

        // Footer status & buttons
        statusLabel = NSTextField(wrappingLabelWithString: "Drop file(s) onto the wheel — or click Choose Files.")
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .labelColor
        statusLabel.frame = NSRect(x: 18, y: 44, width: 374, height: 42)

        let chooseBtn = NSButton(title: "Choose Files...", target: self, action: #selector(chooseFiles))
        chooseBtn.bezelStyle = .rounded
        chooseBtn.frame = NSRect(x: 16, y: 12, width: 120, height: 26)

        revealButton = NSButton(title: "Show in Finder", target: self, action: #selector(revealLastOutput))
        revealButton.bezelStyle = .rounded
        revealButton.frame = NSRect(x: 274, y: 12, width: 120, height: 26)
        revealButton.isHidden = true

        root.addSubview(titleLabel)
        root.addSubview(subtitleLabel)
        root.addSubview(clearButton)
        root.addSubview(shutDownButton)
        root.addSubview(wheelView)
        root.addSubview(statusLabel)
        root.addSubview(chooseBtn)
        root.addSubview(revealButton)

        panel.contentView = root
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "circle.hexagongrid.fill", accessibilityDescription: "Peel")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        let openItem = NSMenuItem(title: "Open Peel Wheel", action: #selector(showAtCursor), keyEquivalent: "p")
        openItem.target = self
        menu.addItem(openItem)

        let shiftToggle = NSMenuItem(title: "Shift + Drag to Summon Wheel", action: #selector(toggleShiftWheel(_:)), keyEquivalent: "")
        shiftToggle.target = self
        shiftToggle.state = .on
        menu.addItem(shiftToggle)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Shut Down & Quit Peel", action: #selector(shutDown), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func installShiftDragMonitor() {
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            guard event.modifierFlags.contains(.shift) else { return }
            let pasteboard = NSPasteboard(name: .drag)
            guard (pasteboard.types ?? []).contains(.fileURL) else { return }
            Task { @MainActor in
                guard let self, self.isShiftWheelEnabled, !self.panel.isVisible else { return }
                self.positionPanelNearCursor()
                self.panel.orderFrontRegardless()
            }
        }
    }

    private func loadFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        droppedURLs = urls
        lastOutputPath = nil
        revealButton.isHidden = true
        clearButton.isHidden = false
        wheelView.isBusy = true
        statusLabel.textColor = .labelColor
        statusLabel.stringValue = "Probing \(urls.count) file(s)..."

        for u in urls {
            touchedDirectories.insert(u.deletingLastPathComponent().path)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let result = PeelBridge.fetchTargets(for: urls)
            DispatchQueue.main.async {
                self.wheelView.isBusy = false
                switch result {
                case .success(let targets):
                    self.wheelView.targets = targets
                    if targets.isEmpty {
                        self.statusLabel.stringValue = "No common valid target format for this mixed selection."
                    } else {
                        self.statusLabel.stringValue = "Click a wedge to convert \(urls.count) file(s) (\(targets.count) verified options)."
                    }
                case .failure(let err):
                    self.wheelView.targets = []
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = err.message
                }
            }
        }
    }

    private func convert(to format: String) {
        guard !droppedURLs.isEmpty, !wheelView.isBusy else { return }
        let urls = droppedURLs
        wheelView.isBusy = true
        revealButton.isHidden = true
        statusLabel.textColor = .labelColor
        statusLabel.stringValue = "Converting \(urls.count) file(s) → .\(format)..."

        DispatchQueue.global(qos: .userInitiated).async {
            let result = PeelBridge.convert(urls: urls, to: format) { proc in
                DispatchQueue.main.async {
                    self.activeProcesses.append(proc)
                }
            }
            DispatchQueue.main.async {
                self.activeProcesses.removeAll { !$0.isRunning }
                self.wheelView.isBusy = false
                switch result {
                case .success(let receipts):
                    let bytes = receipts.reduce(0) { $0 + $1.output_bytes }
                    let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                    self.lastOutputPath = receipts.first?.output
                    self.revealButton.isHidden = self.lastOutputPath == nil
                    self.statusLabel.textColor = .systemGreen
                    self.statusLabel.stringValue = "Verified \(receipts.count) file(s) → .\(format) (\(size))."
                case .failure(let err):
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = err.message
                }
            }
        }
    }

    private func positionPanelNearCursor() {
        let mouse = NSEvent.mouseLocation
        panel.setFrameOrigin(NSPoint(x: mouse.x - 205, y: mouse.y - 235))
    }

    @objc private func chooseFiles() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.allowsMultipleSelection = true
        if open.runModal() == .OK {
            loadFiles(open.urls)
        }
    }

    @objc private func revealLastOutput() {
        guard let path = lastOutputPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func clearAction() {
        droppedURLs = []
        lastOutputPath = nil
        wheelView.targets = []
        clearButton.isHidden = true
        revealButton.isHidden = true
        statusLabel.textColor = .labelColor
        statusLabel.stringValue = "Drop file(s) onto the wheel — or click Choose Files."
    }

    @objc private func showAtCursor() {
        positionPanelNearCursor()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleShiftWheel(_ sender: NSMenuItem) {
        isShiftWheelEnabled.toggle()
        sender.state = isShiftWheelEnabled ? .on : .off
    }

    @objc private func shutDown() {
        statusLabel.stringValue = "Stopping active jobs & cleaning up..."
        for proc in activeProcesses where proc.isRunning {
            proc.terminate()
        }
        activeProcesses.removeAll()
        let dirs = Array(touchedDirectories)
        DispatchQueue.global(qos: .userInitiated).async {
            PeelBridge.shutdown(directories: dirs)
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
