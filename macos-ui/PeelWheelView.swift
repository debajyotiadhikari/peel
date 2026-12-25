import AppKit
import CoreGraphics
import Foundation

// MARK: - Peel v2.0 Liquid Glass Hollow-Donut Radial Wheel

enum WheelVisualState: Equatable {
    case idle
    case probing
    case ready
    case converting(pct: Double, speed: String?)
    case verifying
    case success(label: String, detail: String)
    case failed(message: String)
}

private final class WheelOverlayCanvas: NSView {
    weak var owner: PeelWheelView?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        owner?.drawWheel(in: bounds)
    }
}

final class PeelWheelView: NSView {
    var mode: WheelMode = .convert { didSet { canvasView.needsDisplay = true } }
    var themeMode: PeelThemeMode = .matchSystem { didSet { applyAppearance(); canvasView.needsDisplay = true } }
    var preset: PeelPreset = .balanced { didSet { canvasView.needsDisplay = true } }
    var showModeDock: Bool = true { didSet { canvasView.needsDisplay = true } }
    var isDragSession: Bool = false { didSet { canvasView.needsDisplay = true } }

    var primaryItems: [WheelItem] = [] {
        didSet {
            expandedGroupID = nil
            hoveredItemID = nil
            rebuildGlassMask()
            triggerBloom()
        }
    }
    var visualState: WheelVisualState = .idle {
        didSet { handleStateTransition(from: oldValue, to: visualState) }
    }
    var sourceLabel: String = "Drop files" { didSet { canvasView.needsDisplay = true } }
    var sourceSublabel: String = "or click to browse" { didSet { canvasView.needsDisplay = true } }
    var thumbnail: NSImage? { didSet { canvasView.needsDisplay = true } }

    // Callbacks
    var onDragEnteredFiles: (([URL]) -> Void)?
    var onDropExecute: ((WheelItem, [URL]) -> Void)?
    var onClickExecute: ((WheelItem) -> Void)?
    var onBrowseRequested: (() -> Void)?
    var onModeSwitchRequested: ((WheelMode) -> Void)?
    var onCancelRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onHaptic: ((NSHapticFeedbackManager.FeedbackPattern) -> Void)?

    // Interactive state
    private var hoveredItemID: String?
    private var hoveredHub = false
    private var hoveredDockMode: WheelMode?
    private var hoveredEscChip = false
    private var expandedGroupID: String?
    private var pendingGroupID: String?
    private var groupOpenTimer: Timer?
    private var groupCloseTimer: Timer?
    private var isDragHighlighted = false
    private var activeDragURLs: [URL] = []

    // Animation state (60Hz only while moving — 0.0% idle CPU!)
    private var animTimer: Timer?
    private var bloomProgress: CGFloat = 1.0
    private var fanProgress: CGFloat = 0.0
    private var displayedProgress: CGFloat = 0.0
    private var targetProgress: CGFloat = 0.0
    private var pulsePhase: CGFloat = 0.0
    private var burstProgress: CGFloat = 0.0
    private var shakeTime: CGFloat = 0.0
    private var liftMap: [String: CGFloat] = [:]
    private var trackingArea: NSTrackingArea?

    // Real behind-window blur masked strictly to the individual hollow-donut petals!
    private var backdropBlur: NSVisualEffectView!
    private let canvasView = WheelOverlayCanvas()
    private var dockHitRects: [(mode: WheelMode, rect: NSRect)] = []
    private var escHitRect: NSRect = .zero
    private var hubPillRect: NSRect = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        // Behind-window blur strictly masked to petal shapes — center hole & outer space are 100% transparent!
        backdropBlur = NSVisualEffectView(frame: bounds)
        backdropBlur.autoresizingMask = [.width, .height]
        backdropBlur.blendingMode = .behindWindow
        backdropBlur.state = .active
        backdropBlur.wantsLayer = true
        addSubview(backdropBlur)

        canvasView.frame = bounds
        canvasView.autoresizingMask = [.width, .height]
        canvasView.owner = self
        canvasView.wantsLayer = true
        canvasView.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(canvasView, positioned: .above, relativeTo: backdropBlur)

        applyAppearance()
        rebuildGlassMask()
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        backdropBlur.frame = bounds
        canvasView.frame = bounds
        rebuildGlassMask()
    }

    private func isDark() -> Bool {
        PeelTheme.isDarkAppearance(mode: themeMode)
    }

    private func wheelCenter() -> CGPoint {
        CGPoint(x: bounds.midX, y: bounds.midY + 20)
    }

    private func applyAppearance() {
        let dark = isDark()
        backdropBlur.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        backdropBlur.material = dark ? .hudWindow : .popover
    }

    // MARK: - Preview / Snapshot Support

    func snapAnimationsForRender() {
        bloomProgress = 1.0
        fanProgress = expandedGroupID != nil ? 1.0 : 0.0
        displayedProgress = targetProgress
        burstProgress = 0.5
        rebuildGlassMask()
        canvasView.needsDisplay = true
    }

    func setPreviewState(hoverID: String?, expandedGroup: String? = nil) {
        hoveredItemID = hoverID
        expandedGroupID = expandedGroup
        if let id = hoverID { liftMap[id] = 1.0 }
        snapAnimationsForRender()
    }

    // MARK: - Arc Slots

    private struct ArcSlot {
        let item: WheelItem
        let startRad: CGFloat
        let endRad: CGFloat
        let innerR: CGFloat
        let outerR: CGFloat
        let isSecondary: Bool
    }

    private struct PreviewPetal {
        let label: String
        let startRad: CGFloat
        let endRad: CGFloat
    }

    private func emptyPreviewPetals() -> [PreviewPetal] {
        let labels = ["PNG", "WEBP", "HEIC", "MP4", "MP3", "PDF"]
        let step = (CGFloat.pi * 2.0) / CGFloat(labels.count)
        return labels.enumerated().map { idx, lbl in
            let s = CGFloat.pi / 2.0 - CGFloat(idx) * step
            return PreviewPetal(label: lbl, startRad: s, endRad: s - step)
        }
    }

    private func primarySlots() -> [ArcSlot] {
        guard !primaryItems.isEmpty else { return [] }
        let step = (CGFloat.pi * 2.0) / CGFloat(primaryItems.count)
        // Center top petal nicely at 12 o'clock (just like the mockup!)
        let offset = CGFloat.pi / 2.0 + step / 2.0
        return primaryItems.enumerated().map { idx, item in
            let s = offset - CGFloat(idx) * step
            return ArcSlot(
                item: item,
                startRad: s,
                endRad: s - step,
                innerR: PeelTokens.innerRadius,
                outerR: PeelTokens.outerRadius,
                isSecondary: false
            )
        }
    }

    private func secondarySlots(for parentID: String) -> [ArcSlot] {
        guard let parent = primarySlots().first(where: { $0.item.id == parentID }),
              !parent.item.children.isEmpty else { return [] }
        let children = parent.item.children
        let mid = (parent.startRad + parent.endRad) / 2.0
        let arcEach: CGFloat = 0.44 // ~25.2 deg per child petal
        let total = min(CGFloat.pi * 1.15, CGFloat(children.count) * arcEach)
        let startBase = mid + total / 2.0
        let step = total / CGFloat(children.count)
        return children.enumerated().map { idx, child in
            let s = startBase - CGFloat(idx) * step
            return ArcSlot(
                item: child,
                startRad: s,
                endRad: s - step,
                innerR: PeelTokens.secondaryInnerRadius,
                outerR: PeelTokens.secondaryOuterRadius,
                isSecondary: true
            )
        }
    }

    /// Mask the real macOS behind-window blur strictly to our active rounded petals (hollow center + clean gutters!).
    private func rebuildGlassMask() {
        guard bounds.width > 0 && bounds.height > 0 else { return }
        let center = wheelCenter()
        let img = NSImage(size: bounds.size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.black.cgColor)

            switch self.visualState {
            case .converting, .verifying, .success, .failed:
                // Match progress pill radius exactly (no double halo edge!)
                let r: CGFloat = 54
                ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            default:
                if self.primaryItems.isEmpty {
                    for p in self.emptyPreviewPetals() {
                        let path = PeelGeometry.roundedPetalPath(
                            center: center,
                            innerR: PeelTokens.innerRadius,
                            outerR: PeelTokens.outerRadius,
                            startRad: p.startRad,
                            endRad: p.endRad
                        )
                        ctx.addPath(path)
                        ctx.fillPath()
                    }
                } else {
                    for s in self.primarySlots() {
                        let path = PeelGeometry.roundedPetalPath(
                            center: center,
                            innerR: s.innerR,
                            outerR: s.outerR,
                            startRad: s.startRad,
                            endRad: s.endRad
                        )
                        ctx.addPath(path)
                        ctx.fillPath()
                    }
                    if let gid = self.expandedGroupID, self.fanProgress > 0.05 {
                        for s in self.secondarySlots(for: gid) {
                            let inR = PeelTokens.outerRadius + (s.innerR - PeelTokens.outerRadius) * self.fanProgress
                            let outR = PeelTokens.outerRadius + (s.outerR - PeelTokens.outerRadius) * self.fanProgress
                            let path = PeelGeometry.roundedPetalPath(
                                center: center,
                                innerR: inR,
                                outerR: outR,
                                startRad: s.startRad,
                                endRad: s.endRad,
                                outerCorner: 9,
                                innerCorner: 6
                            )
                            ctx.addPath(path)
                            ctx.fillPath()
                        }
                    }
                }
            }
            return true
        }
        backdropBlur.maskImage = img
    }

    // MARK: - Animation Engine

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func ensureAnimLoop() {
        guard animTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func stopIfIdle() {
        let busy: Bool
        switch visualState {
        case .probing, .verifying, .converting: busy = true
        case .success: busy = burstProgress < 0.99
        case .failed: busy = shakeTime > 0
        default: busy = false
        }
        let liftsDone = liftMap.values.allSatisfy { $0 < 0.01 || $0 > 0.99 }
        let fanDone = (expandedGroupID != nil && fanProgress > 0.99) || (expandedGroupID == nil && fanProgress < 0.01)
        if !busy && bloomProgress > 0.99 && liftsDone && fanDone {
            animTimer?.invalidate()
            animTimer = nil
        }
    }

    private func tick() {
        let step: CGFloat = reduceMotion ? 1.0 : 0.28
        bloomProgress += (1.0 - bloomProgress) * step
        if bloomProgress > 0.995 { bloomProgress = 1.0 }

        let prevFan = fanProgress
        let fanTarget: CGFloat = expandedGroupID != nil ? 1.0 : 0.0
        fanProgress += (fanTarget - fanProgress) * (reduceMotion ? 1.0 : 0.26)
        if abs(fanProgress - fanTarget) < 0.008 { fanProgress = fanTarget }
        if abs(fanProgress - prevFan) > 0.01 { rebuildGlassMask() }

        for item in allVisibleItems() {
            let cur = liftMap[item.id] ?? 0
            let target: CGFloat = (hoveredItemID == item.id || expandedGroupID == item.id) ? 1.0 : 0.0
            let next = cur + (target - cur) * (reduceMotion ? 1.0 : 0.34)
            liftMap[item.id] = abs(next - target) < 0.008 ? target : next
        }

        displayedProgress += (targetProgress - displayedProgress) * 0.20
        pulsePhase += 0.10
        if case .success = visualState { burstProgress = min(1.0, burstProgress + 0.05) }
        if shakeTime > 0 { shakeTime = max(0, shakeTime - 0.05) }

        canvasView.needsDisplay = true
        stopIfIdle()
    }

    func triggerBloom() {
        bloomProgress = reduceMotion ? 1.0 : 0.45
        rebuildGlassMask()
        ensureAnimLoop()
        canvasView.needsDisplay = true
    }

    private func handleStateTransition(from old: WheelVisualState, to new: WheelVisualState) {
        switch new {
        case .converting(let pct, _):
            targetProgress = CGFloat(max(0, min(100, pct))) / 100.0
        case .verifying:
            targetProgress = 1.0
        case .success:
            burstProgress = 0
            onHaptic?(.levelChange)
        case .failed:
            shakeTime = 1.0
            onHaptic?(.generic)
        case .idle, .ready:
            targetProgress = 0
            displayedProgress = 0
            burstProgress = 0
            shakeTime = 0
        case .probing:
            break
        }
        rebuildGlassMask()
        ensureAnimLoop()
        canvasView.needsDisplay = true
    }

    private func allVisibleItems() -> [WheelItem] {
        var list = primaryItems
        if let gid = expandedGroupID, let parent = primaryItems.first(where: { $0.id == gid }) {
            list.append(contentsOf: parent.children)
        }
        return list
    }

    // MARK: - Tracking & Hit-Testing

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func normalizeAngle(_ rad: CGFloat) -> CGFloat {
        var a = rad.truncatingRemainder(dividingBy: CGFloat.pi * 2)
        if a < 0 { a += CGFloat.pi * 2 }
        return a
    }

    private func isRad(_ angle: CGFloat, insideStart s: CGFloat, end e: CGFloat) -> Bool {
        let a = normalizeAngle(angle)
        let ns = normalizeAngle(s)
        let ne = normalizeAngle(e)
        return ns >= ne ? (a <= ns && a >= ne) : (a <= ns || a >= ne)
    }

    private func hitTestItem(at pt: NSPoint) -> WheelItem? {
        guard !primaryItems.isEmpty else { return nil }
        let c = wheelCenter()
        let dist = hypot(pt.x - c.x, pt.y - c.y)
        guard dist >= PeelTokens.innerRadius - 3 else { return nil }
        let ang = atan2(pt.y - c.y, pt.x - c.x)

        if let gid = expandedGroupID, dist >= PeelTokens.secondaryInnerRadius - 4 && dist <= PeelTokens.secondaryOuterRadius + 10 {
            for s in secondarySlots(for: gid) {
                if isRad(ang, insideStart: s.startRad, end: s.endRad) { return s.item }
            }
        }
        if dist <= PeelTokens.outerRadius + 10 {
            for s in primarySlots() {
                if isRad(ang, insideStart: s.startRad, end: s.endRad) { return s.item }
            }
        }
        return nil
    }

    private func updateHover(at pt: NSPoint) {
        let c = wheelCenter()
        let dist = hypot(pt.x - c.x, pt.y - c.y)
        let newHub = primaryItems.isEmpty && (dist < PeelTokens.innerRadius || hubPillRect.contains(pt))
        let newDock = dockHitRects.first(where: { $0.rect.contains(pt) })?.mode
        let newEsc = escHitRect.contains(pt)
        let hit = hitTestItem(at: pt)
        let newID = hit?.id

        if newID != hoveredItemID || newHub != hoveredHub || newDock != hoveredDockMode || newEsc != hoveredEscChip {
            if newID != hoveredItemID && newID != nil { onHaptic?(.alignment) }
            hoveredItemID = newID
            hoveredHub = newHub
            hoveredDockMode = newDock
            hoveredEscChip = newEsc
            ensureAnimLoop()
            canvasView.needsDisplay = true
        }

        if let hit, hit.isGroup {
            groupCloseTimer?.invalidate()
            if expandedGroupID != hit.id && pendingGroupID != hit.id {
                pendingGroupID = hit.id
                groupOpenTimer?.invalidate()
                groupOpenTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self] _ in
                    guard let self, self.pendingGroupID == hit.id else { return }
                    self.expandedGroupID = hit.id
                    self.rebuildGlassMask()
                    self.onHaptic?(.generic)
                    self.ensureAnimLoop()
                }
            }
        } else if let gid = expandedGroupID {
            let insideChild = secondarySlots(for: gid).contains { $0.item.id == newID }
            if !insideChild {
                groupOpenTimer?.invalidate()
                pendingGroupID = nil
                if groupCloseTimer == nil || !(groupCloseTimer?.isValid ?? false) {
                    groupCloseTimer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: false) { [weak self] _ in
                        guard let self else { return }
                        self.expandedGroupID = nil
                        self.rebuildGlassMask()
                        self.ensureAnimLoop()
                    }
                }
            } else {
                groupCloseTimer?.invalidate()
            }
        } else {
            groupOpenTimer?.invalidate()
            pendingGroupID = nil
        }
    }

    // MARK: - Pointer & Drag Events

    override func mouseMoved(with event: NSEvent) {
        if case .converting = visualState { return }
        if case .verifying = visualState { return }
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hoveredItemID = nil
        hoveredHub = false
        hoveredDockMode = nil
        hoveredEscChip = false
        ensureAnimLoop()
        canvasView.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        // 1. Clicking floating `Esc ×` chip dismisses explicitly
        if escHitRect.contains(pt) {
            onCloseRequested?()
            return
        }

        // 2. Clicking bottom dock pill switches modes live!
        if let dock = dockHitRects.first(where: { $0.rect.contains(pt) }) {
            onHaptic?(.alignment)
            onModeSwitchRequested?(dock.mode)
            return
        }

        // 3. Clicking center pill:
        //    - When EMPTY: open file picker (NEVER closes the wheel!)
        //    - When BUSY: cancel active conversion
        //    - When READY: do NOT abruptly close on accidental miss!
        let c = wheelCenter()
        let dist = hypot(pt.x - c.x, pt.y - c.y)
        if dist < PeelTokens.innerRadius || hubPillRect.contains(pt) {
            switch visualState {
            case .converting, .verifying, .probing:
                onCancelRequested?()
            case .idle:
                if primaryItems.isEmpty {
                    onBrowseRequested?()
                }
            default:
                if primaryItems.isEmpty {
                    onBrowseRequested?()
                }
            }
            return
        }

        if case .converting = visualState { return }
        if case .verifying = visualState { return }

        // 4. Clicking a petal executes it!
        if let hit = hitTestItem(at: pt), !hit.isGroup {
            onClickExecute?(hit)
            return
        }

        // 5. Clicking empty outer transparent margin dismisses cleanly
        let activeOuter = expandedGroupID != nil ? PeelTokens.secondaryOuterRadius : PeelTokens.outerRadius
        if dist > activeOuter + 14 {
            onCloseRequested?()
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDragHighlighted = true
        if let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            activeDragURLs = urls
            onDragEnteredFiles?(urls)
        }
        updateHover(at: convert(sender.draggingLocation, from: nil))
        canvasView.needsDisplay = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateHover(at: convert(sender.draggingLocation, from: nil))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragHighlighted = false
        hoveredItemID = nil
        ensureAnimLoop()
        canvasView.needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragHighlighted = false
        let urls = (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? activeDragURLs

        let pt = convert(sender.draggingLocation, from: nil)
        guard !urls.isEmpty else { return false }

        if let hit = hitTestItem(at: pt), !hit.isGroup {
            onDropExecute?(hit, urls)
            return true
        }
        // Dropped onto empty hub or gutter -> load files into the wheel!
        onDragEnteredFiles?(urls)
        return true
    }

    // MARK: - CoreGraphics Liquid Glass Rendering

    fileprivate func drawWheel(in rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let dark = isDark()
        let shakeX: CGFloat = shakeTime > 0 ? sin(shakeTime * 30.0) * 6.0 * shakeTime : 0
        let center = CGPoint(x: wheelCenter().x + shakeX, y: wheelCenter().y)
        let scale: CGFloat = reduceMotion ? 1.0 : (0.76 + 0.24 * easeOutSpring(bloomProgress))

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -center.x, y: -center.y)

        switch visualState {
        case .converting, .verifying, .success, .failed:
            drawCompactStatusPill(ctx: ctx, center: center, dark: dark)
        default:
            if primaryItems.isEmpty {
                drawEmptyRing(ctx: ctx, center: center, dark: dark)
                drawEmptyCenterPill(ctx: ctx, center: center, dark: dark)
            } else {
                // Primary ring petals (calm neutral glass at rest, ONE Solar Tangerine hover!)
                for slot in primarySlots() {
                    let lift = liftMap[slot.item.id] ?? 0
                    let isExpanded = (expandedGroupID == slot.item.id)
                    let childHovered = isExpanded && hoveredItemID != nil && hoveredItemID != slot.item.id
                    drawPetal(
                        ctx: ctx,
                        center: center,
                        innerR: slot.innerR + lift * 1.5,
                        outerR: slot.outerR + lift * 5.0,
                        startRad: slot.startRad,
                        endRad: slot.endRad,
                        item: slot.item,
                        isSecondary: false,
                        highlight: childHovered ? 0.34 : max(lift, isExpanded ? 0.85 : 0.0),
                        dark: dark
                    )
                }

                // Overflow fan-out outer arc (independent rounded petals — ZERO dead dark circle!)
                if let gid = expandedGroupID, fanProgress > 0.02 {
                    for slot in secondarySlots(for: gid) {
                        let lift = liftMap[slot.item.id] ?? 0
                        let inR = PeelTokens.outerRadius + (slot.innerR - PeelTokens.outerRadius) * fanProgress
                        let outR = PeelTokens.outerRadius + (slot.outerR - PeelTokens.outerRadius) * fanProgress + lift * 4.0
                        ctx.saveGState()
                        ctx.setAlpha(fanProgress)
                        drawPetal(
                            ctx: ctx,
                            center: center,
                            innerR: inR,
                            outerR: outR,
                            startRad: slot.startRad,
                            endRad: slot.endRad,
                            item: slot.item,
                            isSecondary: true,
                            highlight: lift,
                            dark: dark
                        )
                        ctx.restoreGState()
                    }
                }

                drawCenterFilePill(ctx: ctx, center: center, dark: dark)
            }
        }

        ctx.restoreGState()

        // Bottom clickable mode switcher dock pill (outside wheel scale for razor sharpness)
        if showModeDock {
            switch visualState {
            case .converting, .verifying, .success, .failed:
                dockHitRects = []
                escHitRect = .zero
            default:
                drawModeDock(ctx: ctx, center: center, dark: dark)
            }
        }
    }

    private func drawEmptyRing(ctx: CGContext, center: CGPoint, dark: Bool) {
        for p in emptyPreviewPetals() {
            let path = PeelGeometry.roundedPetalPath(
                center: center,
                innerR: PeelTokens.innerRadius,
                outerR: PeelTokens.outerRadius,
                startRad: p.startRad,
                endRad: p.endRad
            )

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -5),
                blur: 14,
                color: NSColor.black.withAlphaComponent(dark ? 0.34 : 0.11).cgColor
            )
            ctx.addPath(path)
            ctx.setFillColor(PeelTokens.petalFillBottom(dark: dark).withAlphaComponent(dark ? 0.50 : 0.56).cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            drawGradientFill(
                ctx: ctx,
                center: center,
                topColor: PeelTokens.petalFillTop(dark: dark).withAlphaComponent(dark ? 0.52 : 0.66),
                bottomColor: PeelTokens.petalFillBottom(dark: dark).withAlphaComponent(dark ? 0.44 : 0.50),
                isHighlight: false
            )
            ctx.restoreGState()

            ctx.addPath(path)
            ctx.setStrokeColor((isDragHighlighted ? PeelTokens.accentSolid.withAlphaComponent(0.55) : PeelTokens.petalBorder(dark: dark)).cgColor)
            ctx.setLineWidth(isDragHighlighted ? 1.2 : 0.75)
            ctx.strokePath()

            let midRad = (p.startRad + p.endRad) / 2.0
            let lr = (PeelTokens.innerRadius + PeelTokens.outerRadius) / 2.0
            let pt = NSPoint(x: center.x + cos(midRad) * lr, y: center.y + sin(midRad) * lr)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: PeelTokens.roundedFont(size: 12.5, weight: .semibold),
                .foregroundColor: PeelTokens.inkSecondary(dark: dark).withAlphaComponent(dark ? 0.46 : 0.50),
                .kern: 0.4,
            ]
            let s = p.label as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: pt.x - sz.width / 2, y: pt.y - sz.height / 2), withAttributes: attrs)
        }
    }

    private func drawPetal(
        ctx: CGContext,
        center: CGPoint,
        innerR: CGFloat,
        outerR: CGFloat,
        startRad: CGFloat,
        endRad: CGFloat,
        item: WheelItem,
        isSecondary: Bool,
        highlight: CGFloat,
        dark: Bool
    ) {
        let path = PeelGeometry.roundedPetalPath(
            center: center,
            innerR: innerR,
            outerR: outerR,
            startRad: startRad,
            endRad: endRad,
            outerCorner: isSecondary ? 9.0 : PeelTokens.outerCornerRadius,
            innerCorner: isSecondary ? 6.0 : PeelTokens.innerCornerRadius
        )

        // 1. Soft elevation shadow (warm amber glow ONLY when hovered!)
        ctx.saveGState()
        if highlight > 0.15 {
            ctx.setShadow(
                offset: CGSize(width: 0, height: -4),
                blur: 14 + 6 * highlight,
                color: PeelTokens.accentSolid.withAlphaComponent(0.38 * highlight).cgColor
            )
        } else {
            ctx.setShadow(
                offset: CGSize(width: 0, height: -6),
                blur: 14,
                color: NSColor.black.withAlphaComponent(dark ? 0.40 : 0.12).cgColor
            )
        }
        ctx.addPath(path)
        ctx.setFillColor((highlight > 0.45 ? PeelTokens.accentSolid : PeelTokens.petalFillBottom(dark: dark)).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // 2. Clipped frosted glass OR Solar Tangerine gradient fill
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        drawGradientFill(
            ctx: ctx,
            center: center,
            topColor: PeelTokens.petalFillTop(dark: dark),
            bottomColor: PeelTokens.petalFillBottom(dark: dark),
            isHighlight: highlight > 0.10,
            highlightAlpha: highlight
        )
        // Subtle inner caustic rim highlight
        ctx.addPath(path)
        let innerSpec = highlight > 0.4
            ? NSColor.white.withAlphaComponent(0.45 * highlight)
            : PeelTokens.petalInnerSpecular(dark: dark)
        ctx.setStrokeColor(innerSpec.cgColor)
        ctx.setLineWidth(1.3)
        ctx.strokePath()
        ctx.restoreGState()

        // 3. Crisp hairline border
        ctx.addPath(path)
        let border = highlight > 0.4
            ? NSColor(srgbRed: 0.78, green: 0.30, blue: 0.08, alpha: 0.55)
            : PeelTokens.petalBorder(dark: dark)
        ctx.setStrokeColor(border.cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()

        // 4. Label (PURE Typography for Format petals — unique monochrome SF Symbol for Tool/Action/Group petals!)
        let midRad = (startRad + endRad) / 2.0
        let lr = (innerR + outerR) / 2.0
        let mid = CGPoint(x: center.x + cos(midRad) * lr, y: center.y + sin(midRad) * lr)
        let textColor: NSColor = highlight > 0.42 ? .white : PeelTokens.inkPrimary(dark: dark)

        let isFormatPetal: Bool = {
            if case .convert = item.actionKind { return true }
            return false
        }()

        if isFormatPetal {
            let fontSize: CGFloat = isSecondary ? 11.5 : (item.label.count >= 5 ? 12.0 : 13.5)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: PeelTokens.roundedFont(size: fontSize, weight: .bold),
                .foregroundColor: textColor,
                .kern: 0.35,
            ]
            let s = item.label as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: mid.x - sz.width / 2, y: mid.y - sz.height / 2 + 0.5), withAttributes: attrs)
        } else {
            // Unique monochrome SF Symbol above crisp small uppercase label
            let iconSize: CGFloat = isSecondary ? 13 : 16.5
            let cleanLabel = item.label.replacingOccurrences(of: " ▸", with: "")
            if let sym = NSImage(systemSymbolName: item.symbol, accessibilityDescription: cleanLabel) {
                let cfg = NSImage.SymbolConfiguration(pointSize: iconSize, weight: .medium)
                if let styled = sym.withSymbolConfiguration(cfg) {
                    let tinted = tint(image: styled, color: textColor)
                    let box = iconSize + 4
                    tinted.draw(in: NSRect(x: mid.x - box / 2, y: mid.y - 1, width: box, height: box))
                }
            }
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: PeelTokens.roundedFont(size: isSecondary ? 7.8 : 8.6, weight: .semibold),
                .foregroundColor: textColor.withAlphaComponent(highlight > 0.42 ? 0.98 : 0.88),
                .kern: 0.25,
            ]
            let s = cleanLabel as NSString
            let sz = s.size(withAttributes: labelAttrs)
            s.draw(at: NSPoint(x: mid.x - sz.width / 2, y: mid.y - sz.height - 2), withAttributes: labelAttrs)
        }
    }

    private func drawGradientFill(
        ctx: CGContext,
        center: CGPoint,
        topColor: NSColor,
        bottomColor: NSColor,
        isHighlight: Bool,
        highlightAlpha: CGFloat = 1.0
    ) {
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(
            colorsSpace: cs,
            colors: [topColor.cgColor, bottomColor.cgColor] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                g,
                start: CGPoint(x: center.x, y: center.y + PeelTokens.outerRadius),
                end: CGPoint(x: center.x, y: center.y - PeelTokens.outerRadius),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        if isHighlight && highlightAlpha > 0.01 {
            ctx.saveGState()
            ctx.setAlpha(highlightAlpha)
            if let hg = CGGradient(
                colorsSpace: cs,
                colors: [PeelTokens.accentEnd.cgColor, PeelTokens.accentStart.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    hg,
                    start: CGPoint(x: center.x - 40, y: center.y + PeelTokens.outerRadius),
                    end: CGPoint(x: center.x + 40, y: center.y - PeelTokens.outerRadius),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Hollow-Center Floating Frosted Pills

    private func drawEmptyCenterPill(ctx: CGContext, center: CGPoint, dark: Bool) {
        let w: CGFloat = 104
        let h: CGFloat = 66
        let rect = NSRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
        hubPillRect = rect
        let pill = NSBezierPath(roundedRect: rect, xRadius: 22, yRadius: 22)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -4),
            blur: 14,
            color: (hoveredHub || isDragHighlighted
                ? PeelTokens.accentSolid.withAlphaComponent(0.32)
                : NSColor.black.withAlphaComponent(dark ? 0.36 : 0.12)).cgColor
        )
        PeelTokens.pillFill(dark: dark).setFill()
        pill.fill()
        ctx.restoreGState()

        let stroke = (hoveredHub || isDragHighlighted)
            ? PeelTokens.accentSolid.withAlphaComponent(0.85)
            : PeelTokens.pillBorder(dark: dark)
        stroke.setStroke()
        pill.lineWidth = (hoveredHub || isDragHighlighted) ? 1.4 : 0.85
        pill.stroke()

        let iconColor = (hoveredHub || isDragHighlighted) ? PeelTokens.accentSolid : PeelTokens.inkPrimary(dark: dark)
        if let sym = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: "Drop files") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 14.5, weight: .semibold)
            if let styled = sym.withSymbolConfiguration(cfg) {
                let tinted = tint(image: styled, color: iconColor)
                tinted.draw(in: NSRect(x: center.x - 9, y: center.y + 5, width: 18, height: 18))
            }
        }

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: PeelTokens.roundedFont(size: 10.5, weight: .bold),
            .foregroundColor: iconColor,
        ]
        let t = "Drop files" as NSString
        let ts = t.size(withAttributes: titleAttrs)
        t.draw(at: NSPoint(x: center.x - ts.width / 2, y: center.y - 10), withAttributes: titleAttrs)

        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .medium),
            .foregroundColor: PeelTokens.inkSecondary(dark: dark),
        ]
        let sub = "or click to browse" as NSString
        let ss = sub.size(withAttributes: subAttrs)
        sub.draw(at: NSPoint(x: center.x - ss.width / 2, y: center.y - 22), withAttributes: subAttrs)
    }

    private func drawCenterFilePill(ctx: CGContext, center: CGPoint, dark: Bool) {
        let hoveredItem = hoveredItemID.flatMap { id in allVisibleItems().first(where: { $0.id == id }) }

        let mainText: String
        let subText: String?
        let showThumb: Bool

        if let item = hoveredItem {
            mainText = item.label.replacingOccurrences(of: " ▸", with: "")
            subText = item.subtitle
            showThumb = false
        } else {
            mainText = sourceLabel
            subText = sourceSublabel
            showThumb = thumbnail != nil
        }

        let mainAttrs: [NSAttributedString.Key: Any] = [
            .font: PeelTokens.roundedFont(size: showThumb ? 10.5 : 11.5, weight: .bold),
            .foregroundColor: hoveredItem != nil ? PeelTokens.accentSolid : PeelTokens.inkPrimary(dark: dark),
        ]
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: PeelTokens.monoDigits(size: 8.5, weight: .medium),
            .foregroundColor: PeelTokens.inkSecondary(dark: dark),
        ]

        let mSz = (mainText as NSString).size(withAttributes: mainAttrs)
        let sSz = subText.map { ($0 as NSString).size(withAttributes: subAttrs) } ?? .zero
        let textW = max(mSz.width, sSz.width)
        let thumbW: CGFloat = showThumb ? 26 : 0
        let pillW = min(98, max(72, textW + thumbW + 18))
        let pillH: CGFloat = subText != nil ? 38 : 30

        let rect = NSRect(x: center.x - pillW / 2, y: center.y - pillH / 2, width: pillW, height: pillH)
        hubPillRect = rect
        let pill = NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -3),
            blur: 12,
            color: NSColor.black.withAlphaComponent(dark ? 0.34 : 0.12).cgColor
        )
        PeelTokens.pillFill(dark: dark).setFill()
        pill.fill()
        ctx.restoreGState()

        PeelTokens.pillBorder(dark: dark).setStroke()
        pill.lineWidth = 0.9
        pill.stroke()

        var textX = rect.minX + 9
        if showThumb, let thumb = thumbnail {
            let tRect = NSRect(x: rect.minX + 7, y: rect.midY - 10, width: 20, height: 20)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: tRect, xRadius: 5, yRadius: 5).addClip()
            thumb.draw(in: tRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
            textX = tRect.maxX + 6
        } else {
            textX = rect.midX - textW / 2
        }

        let maxTextW = rect.maxX - textX - 8
        let mainDrawRect = NSRect(x: textX, y: subText != nil ? rect.midY + 0 : rect.midY - mSz.height / 2, width: max(20, maxTextW), height: mSz.height + 1)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        style.alignment = showThumb ? .left : .center
        var mA = mainAttrs
        mA[.paragraphStyle] = style
        (mainText as NSString).draw(in: mainDrawRect, withAttributes: mA)

        if let subText {
            var sA = subAttrs
            sA[.paragraphStyle] = style
            let subRect = NSRect(x: textX, y: rect.midY - sSz.height - 1, width: max(20, maxTextW), height: sSz.height + 1)
            (subText as NSString).draw(in: subRect, withAttributes: sA)
        }
    }

    private func drawCompactStatusPill(ctx: CGContext, center: CGPoint, dark: Bool) {
        let r: CGFloat = 54
        let rect = NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        let bg = NSBezierPath(ovalIn: rect)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -6),
            blur: 20,
            color: NSColor.black.withAlphaComponent(dark ? 0.42 : 0.16).cgColor
        )
        PeelTokens.pillFill(dark: dark).setFill()
        bg.fill()
        ctx.restoreGState()

        PeelTokens.petalBorder(dark: dark).setStroke()
        bg.lineWidth = 1.0
        bg.stroke()

        // Track ring
        let trackR = r - 6
        let track = NSBezierPath(ovalIn: NSRect(x: center.x - trackR, y: center.y - trackR, width: trackR * 2, height: trackR * 2))
        (dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.08)).setStroke()
        track.lineWidth = 3.5
        track.stroke()

        var title = ""
        var sub = ""
        var color = PeelTokens.inkPrimary(dark: dark)

        switch visualState {
        case .probing:
            title = "PROBE"
            sub = "checking…"
            drawArc(center: center, r: trackR, fraction: 0.28, startDeg: 90 - pulsePhase * 55, color: PeelTokens.accentSolid)
        case .converting(let pct, let speed):
            title = "\(Int(pct.rounded()))%"
            sub = speed ?? "encoding"
            drawArc(center: center, r: trackR, fraction: max(0.04, displayedProgress), startDeg: 90, color: PeelTokens.accentSolid)
        case .verifying:
            title = "VERIFY"
            sub = "integrity"
            let alpha = 0.5 + 0.5 * sin(pulsePhase)
            drawArc(center: center, r: trackR, fraction: 1.0, startDeg: 90, color: PeelTokens.accentSolid.withAlphaComponent(alpha))
        case .success(let lbl, let detail):
            title = lbl
            sub = detail
            color = PeelTokens.success
            drawArc(center: center, r: trackR, fraction: 1.0, startDeg: 90, color: PeelTokens.success)
        case .failed:
            title = "STOPPED"
            sub = "safe • intact"
            color = PeelTokens.error
            drawArc(center: center, r: trackR, fraction: 1.0, startDeg: 90, color: PeelTokens.error)
        default: break
        }

        let tAttrs: [NSAttributedString.Key: Any] = [
            .font: PeelTokens.monoDigits(size: title.count > 5 ? 12 : 17, weight: .bold),
            .foregroundColor: color,
        ]
        let sAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: PeelTokens.inkSecondary(dark: dark),
        ]
        let ts = (title as NSString).size(withAttributes: tAttrs)
        let ss = (sub as NSString).size(withAttributes: sAttrs)
        (title as NSString).draw(at: NSPoint(x: center.x - ts.width / 2, y: center.y + 1), withAttributes: tAttrs)
        (sub as NSString).draw(at: NSPoint(x: center.x - ss.width / 2, y: center.y - ss.height - 2), withAttributes: sAttrs)
    }

    // MARK: - Bottom Floating Mode Dock Pill (`⇧ Convert` / `⌘ Tools` / `⌃ Actions`)

    private func drawModeDock(ctx: CGContext, center: CGPoint, dark: Bool) {
        let items: [(WheelMode, String, String)] = [
            (.convert, "⇧", "Convert"),
            (.tools,   "⌘", "Tools"),
            (.actions, "⌃", "Actions"),
        ]
        let showEsc = !isDragSession
        let itemW: CGFloat = 78
        let escW: CGFloat = showEsc ? 38 : 0
        let pad: CGFloat = 4
        let dockW = CGFloat(items.count) * itemW + (showEsc ? escW + 4 : 0) + pad * 2
        let dockH: CGFloat = 32
        let dockY: CGFloat = (expandedGroupID != nil)
            ? max(12, center.y - PeelTokens.secondaryOuterRadius - 42)
            : max(18, center.y - PeelTokens.outerRadius - 50)
        let dockRect = NSRect(x: center.x - dockW / 2, y: dockY, width: dockW, height: dockH)

        let bgPath = NSBezierPath(roundedRect: dockRect, xRadius: dockH / 2, yRadius: dockH / 2)
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -4),
            blur: 14,
            color: NSColor.black.withAlphaComponent(dark ? 0.36 : 0.12).cgColor
        )
        PeelTokens.pillFill(dark: dark).setFill()
        bgPath.fill()
        ctx.restoreGState()

        PeelTokens.pillBorder(dark: dark).setStroke()
        bgPath.lineWidth = 0.8
        bgPath.stroke()

        dockHitRects = []
        var x = dockRect.minX + pad
        for (m, keySym, title) in items {
            let r = NSRect(x: x, y: dockRect.minY + 3, width: itemW, height: dockH - 6)
            dockHitRects.append((m, r))

            let active = (mode == m)
            let hovered = (hoveredDockMode == m)
            if active || hovered {
                let chip = NSBezierPath(roundedRect: r, xRadius: (dockH - 6) / 2, yRadius: (dockH - 6) / 2)
                if active {
                    PeelTokens.accentSolid.setFill()
                } else {
                    (dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.06)).setFill()
                }
                chip.fill()
            }

            let fg = active ? NSColor.white : PeelTokens.inkPrimary(dark: dark).withAlphaComponent(0.86)
            let label = "\(keySym) \(title)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: PeelTokens.roundedFont(size: 10.5, weight: active ? .bold : .medium),
                .foregroundColor: fg,
            ]
            let sz = label.size(withAttributes: attrs)
            label.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2 + 0.5), withAttributes: attrs)
            x += itemW
        }

        if showEsc {
            let r = NSRect(x: x + 4, y: dockRect.minY + 4, width: escW, height: dockH - 8)
            escHitRect = r
            let chip = NSBezierPath(roundedRect: r, xRadius: (dockH - 8) / 2, yRadius: (dockH - 8) / 2)
            (hoveredEscChip
                ? NSColor.systemRed.withAlphaComponent(0.18)
                : (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06))).setFill()
            chip.fill()
            let escLbl = "Esc" as NSString
            let eAttrs: [NSAttributedString.Key: Any] = [
                .font: PeelTokens.roundedFont(size: 9.5, weight: .semibold),
                .foregroundColor: hoveredEscChip ? PeelTokens.error : PeelTokens.inkSecondary(dark: dark),
            ]
            let es = escLbl.size(withAttributes: eAttrs)
            escLbl.draw(at: NSPoint(x: r.midX - es.width / 2, y: r.midY - es.height / 2 + 0.5), withAttributes: eAttrs)
        } else {
            escHitRect = .zero
        }
    }

    private func drawArc(center: CGPoint, r: CGFloat, fraction: CGFloat, startDeg: CGFloat, color: NSColor) {
        let p = NSBezierPath()
        p.appendArc(withCenter: center, radius: r, startAngle: startDeg, endAngle: startDeg - 360.0 * fraction, clockwise: true)
        p.lineCapStyle = .round
        p.lineWidth = 3.5
        color.setStroke()
        p.stroke()
    }

    private func easeOutSpring(_ t: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.25
        let c3 = c1 + 1
        return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
    }

    private func tint(image: NSImage, color: NSColor) -> NSImage {
        let out = NSImage(size: image.size)
        out.lockFocus()
        color.set()
        let r = NSRect(origin: .zero, size: image.size)
        image.draw(in: r)
        r.fill(using: .sourceAtop)
        out.unlockFocus()
        return out
    }
}
