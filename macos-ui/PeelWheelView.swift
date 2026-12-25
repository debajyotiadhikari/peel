import AppKit
import QuickLookThumbnailing

// MARK: - Native macOS Liquid Glass Dual-Ring Radial Wheel

enum WheelVisualState: Equatable {
    case idle
    case probing
    case ready
    case converting(pct: Double, speed: String?)
    case verifying
    case success(label: String, detail: String)
    case failed(message: String)
}

/// Transparent overlay canvas that always renders above the glass surface.
private final class WheelCanvasView: NSView {
    weak var owner: PeelWheelView?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        owner?.drawOverlay(in: bounds)
    }
}

final class PeelWheelView: NSView {
    var mode: WheelMode = .convert { didSet { canvasView.needsDisplay = true } }
    var themeMode: PeelThemeMode = .matchSystem { didSet { applyAppearance(); canvasView.needsDisplay = true } }
    var preset: PeelPreset = .balanced { didSet { canvasView.needsDisplay = true } }
    var primaryItems: [WheelItem] = [] {
        didSet {
            expandedGroupID = nil
            hoveredItemID = nil
            updateGlassGeometry()
            triggerBloom()
        }
    }
    var visualState: WheelVisualState = .idle {
        didSet { handleStateTransition(from: oldValue, to: visualState) }
    }
    var sourceLabel: String = "DROP" { didSet { canvasView.needsDisplay = true } }
    var sourceSublabel: String = "any file" { didSet { canvasView.needsDisplay = true } }
    var thumbnail: NSImage? { didSet { canvasView.needsDisplay = true } }

    func snapAnimationsForRender() {
        bloomProgress = 1.0
        fanProgress = expandedGroupID != nil ? 1.0 : 0.0
        displayedProgress = targetProgress
        burstProgress = 0.45
        updateGlassGeometry()
        canvasView.needsDisplay = true
    }

    func setDebugPreview(hoverID: String?, expandedGroup: String?) {
        hoveredItemID = hoverID
        expandedGroupID = expandedGroup
        if let id = hoverID, let item = allVisibleItems().first(where: { $0.id == id }) {
            liftMap[id] = 1.0
            selectedAccentColor = item.family.accentColor
        }
        snapAnimationsForRender()
    }

    // Callbacks
    var onDragEnteredFiles: (([URL]) -> Void)?
    var onDropExecute: ((WheelItem, [URL]) -> Void)?
    var onClickExecute: ((WheelItem) -> Void)?
    var onCancelRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onHaptic: ((NSHapticFeedbackManager.FeedbackPattern) -> Void)?

    // Geometry (500 x 524 transparent HUD canvas)
    private let hubRadius: CGFloat = 56
    private let primaryInner: CGFloat = 62
    private let primaryOuter: CGFloat = 144
    private let secondaryInner: CGFloat = 152
    private let secondaryOuter: CGFloat = 216

    // Interactive state
    private var hoveredItemID: String?
    private var expandedGroupID: String?
    private var pendingGroupID: String?
    private var groupOpenTimer: Timer?
    private var groupCloseTimer: Timer?
    private var cursorAngleRad: CGFloat?
    private var isDragHighlighted = false
    private var activeDragURLs: [URL] = []
    private var selectedAccentColor: NSColor = PeelFamily.image.accentColor

    // Smooth animation state (60Hz timer only while animating)
    private var animTimer: Timer?
    private var bloomProgress: CGFloat = 1.0
    private var fanProgress: CGFloat = 0
    private var displayedProgress: CGFloat = 0
    private var targetProgress: CGFloat = 0
    private var pulsePhase: CGFloat = 0
    private var burstProgress: CGFloat = 0
    private var shakeTime: CGFloat = 0
    private var liftMap: [String: CGFloat] = [:]
    private var trackingArea: NSTrackingArea?

    // Native Liquid Glass view (macOS 26/27 `NSGlassEffectView`) with clean fallback for macOS 13–15
    private var glassHost: NSView!
    private var fallbackEffect: NSVisualEffectView?
    private let canvasView = WheelCanvasView()
    private let closeButton = NSButton()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView(frame: .zero)
            g.style = .clear
            if #available(macOS 27.0, *) {
                g.effectIsInteractive = true
            }
            addSubview(g)
            glassHost = g
        } else {
            let v = NSVisualEffectView(frame: .zero)
            v.blendingMode = .behindWindow
            v.state = .active
            v.wantsLayer = true
            addSubview(v)
            glassHost = v
            fallbackEffect = v
        }

        // Canvas strictly ABOVE glassHost (never hidden behind blur!)
        canvasView.frame = bounds
        canvasView.autoresizingMask = [.width, .height]
        canvasView.owner = self
        canvasView.wantsLayer = true
        canvasView.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(canvasView, positioned: .above, relativeTo: glassHost)

        // Subtle floating circular close (`×`) button on top-right outside lens
        closeButton.isBordered = false
        closeButton.title = ""
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = .labelColor
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .bold)
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.wantsLayer = true
        closeButton.layer?.cornerRadius = 13
        closeButton.layer?.borderWidth = 0.75
        addSubview(closeButton, positioned: .above, relativeTo: canvasView)

        updateGlassGeometry()
        applyAppearance()
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func closeClicked() {
        onCloseRequested?()
    }

    override func layout() {
        super.layout()
        canvasView.frame = bounds
        updateGlassGeometry()
    }

    private func wheelCenter() -> NSPoint {
        NSPoint(x: bounds.midX, y: bounds.midY - 8)
    }

    private func glassRadius() -> CGFloat {
        switch visualState {
        case .converting, .verifying, .success:
            return hubRadius + 30
        default:
            return expandedGroupID != nil ? secondaryOuter + 14 : primaryOuter + 16
        }
    }

    private func isDark() -> Bool {
        PeelTheme.isDarkAppearance(mode: themeMode)
    }

    private func applyAppearance() {
        let dark = isDark()
        let app = NSAppearance(named: dark ? .darkAqua : .aqua)
        if #available(macOS 26.0, *), let g = glassHost as? NSGlassEffectView {
            g.appearance = app
            g.style = dark ? .clear : .regular
            g.tintColor = dark
                ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.28)
                : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.34)
        } else if let v = fallbackEffect {
            v.appearance = app
            v.material = dark ? .hudWindow : .popover
        }

        closeButton.contentTintColor = dark ? .white.withAlphaComponent(0.85) : .black.withAlphaComponent(0.75)
        closeButton.layer?.backgroundColor = (dark ? NSColor.black.withAlphaComponent(0.45) : NSColor.white.withAlphaComponent(0.72)).cgColor
        closeButton.layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.26) : NSColor.black.withAlphaComponent(0.14)).cgColor
    }

    private func updateGlassGeometry() {
        let r = glassRadius()
        let c = wheelCenter()
        let glassFrame = NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        glassHost.frame = glassFrame

        if #available(macOS 26.0, *), let g = glassHost as? NSGlassEffectView {
            g.cornerRadius = r
        } else if let v = fallbackEffect {
            let maskImg = NSImage(size: glassFrame.size, flipped: false) { rect in
                NSColor.black.setFill()
                NSBezierPath(ovalIn: rect).fill()
                return true
            }
            v.maskImage = maskImg
        }

        // Position crisp floating `×` button cleanly near upper-right edge of the lens
        let bx = min(bounds.width - 30, c.x + cos(.pi / 4.0) * (r + 14) - 13)
        let by = min(bounds.height - 30, c.y + sin(.pi / 4.0) * (r + 14) - 13)
        closeButton.frame = NSRect(x: bx, y: by, width: 26, height: 26)
    }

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

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Animation Loop

    private func ensureAnimLoop() {
        guard animTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tickAnimation()
        }
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func stopAnimLoopIfIdle() {
        let busyState: Bool
        switch visualState {
        case .probing, .verifying, .converting: busyState = true
        case .success: busyState = burstProgress < 0.99
        case .failed: busyState = shakeTime > 0
        default: busyState = false
        }
        let liftsSettled = liftMap.values.allSatisfy { $0 < 0.01 || $0 > 0.99 }
        let fanSettled = (expandedGroupID != nil && fanProgress > 0.99) || (expandedGroupID == nil && fanProgress < 0.01)
        if !busyState && bloomProgress > 0.99 && liftsSettled && fanSettled {
            animTimer?.invalidate()
            animTimer = nil
        }
    }

    private func tickAnimation() {
        let step: CGFloat = reduceMotion ? 1.0 : 0.24
        bloomProgress += (1.0 - bloomProgress) * step
        if bloomProgress > 0.995 { bloomProgress = 1.0 }

        let fanTarget: CGFloat = expandedGroupID != nil ? 1.0 : 0.0
        fanProgress += (fanTarget - fanProgress) * (reduceMotion ? 1.0 : 0.24)
        if abs(fanProgress - fanTarget) < 0.005 { fanProgress = fanTarget }

        for item in allVisibleItems() {
            let cur = liftMap[item.id] ?? 0
            let target: CGFloat = (hoveredItemID == item.id || expandedGroupID == item.id) ? 1.0 : 0.0
            let next = cur + (target - cur) * (reduceMotion ? 1.0 : 0.28)
            liftMap[item.id] = abs(next - target) < 0.005 ? target : next
        }

        displayedProgress += (targetProgress - displayedProgress) * 0.18
        pulsePhase += 0.09
        if case .success = visualState { burstProgress = min(1.0, burstProgress + 0.045) }
        if shakeTime > 0 { shakeTime = max(0, shakeTime - 0.045) }

        canvasView.needsDisplay = true
        stopAnimLoopIfIdle()
    }

    func triggerBloom() {
        bloomProgress = reduceMotion ? 1.0 : 0.22
        ensureAnimLoop()
        canvasView.needsDisplay = true
    }

    private func handleStateTransition(from old: WheelVisualState, to new: WheelVisualState) {
        switch new {
        case .converting(let pct, _):
            targetProgress = CGFloat(max(0, min(100, pct))) / 100.0
            updateGlassGeometry()
        case .verifying:
            targetProgress = 1.0
            updateGlassGeometry()
        case .success:
            burstProgress = 0
            updateGlassGeometry()
            onHaptic?(.levelChange)
        case .failed:
            shakeTime = 1.0
            updateGlassGeometry()
            onHaptic?(.generic)
        case .idle, .ready:
            targetProgress = 0
            displayedProgress = 0
            burstProgress = 0
            shakeTime = 0
            updateGlassGeometry()
        case .probing:
            updateGlassGeometry()
        }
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

    // MARK: - Geometry & Hit-Testing

    private struct ArcSlot {
        let item: WheelItem
        let startDeg: CGFloat
        let endDeg: CGFloat
        let innerR: CGFloat
        let outerR: CGFloat
        let isSecondary: Bool
    }

    private func primarySlots() -> [ArcSlot] {
        guard !primaryItems.isEmpty else { return [] }
        let count = primaryItems.count
        let stepDeg = 360.0 / CGFloat(count)
        let gapDeg = min(4.2, stepDeg * 0.10)
        return primaryItems.enumerated().map { idx, item in
            let start = 90.0 - CGFloat(idx) * stepDeg - gapDeg / 2.0
            let end = 90.0 - CGFloat(idx + 1) * stepDeg + gapDeg / 2.0
            return ArcSlot(item: item, startDeg: start, endDeg: end, innerR: primaryInner, outerR: primaryOuter, isSecondary: false)
        }
    }

    private func secondarySlots(for parentID: String) -> [ArcSlot] {
        guard let parentSlot = primarySlots().first(where: { $0.item.id == parentID }) else { return [] }
        let children = parentSlot.item.children
        guard !children.isEmpty else { return [] }

        let midDeg = (parentSlot.startDeg + parentSlot.endDeg) / 2.0
        let arcPerChild: CGFloat = 30.0
        let totalSpan = min(225.0, CGFloat(children.count) * arcPerChild)
        let startBase = midDeg + totalSpan / 2.0
        let step = totalSpan / CGFloat(children.count)
        let gap: CGFloat = 3.2

        return children.enumerated().map { idx, child in
            let start = startBase - CGFloat(idx) * step - gap / 2.0
            let end = startBase - CGFloat(idx + 1) * step + gap / 2.0
            return ArcSlot(item: child, startDeg: start, endDeg: end, innerR: secondaryInner, outerR: secondaryOuter, isSecondary: true)
        }
    }

    private func angleDeg(for pt: NSPoint) -> CGFloat {
        let center = wheelCenter()
        var deg = atan2(pt.y - center.y, pt.x - center.x) * 180.0 / .pi
        if deg < 0 { deg += 360.0 }
        return deg
    }

    private func isAngle(_ deg: CGFloat, insideStart start: CGFloat, end: CGFloat) -> Bool {
        let s = (start.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let e = (end.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let d = (deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return s >= e ? (d <= s && d >= e) : (d <= s || d >= e)
    }

    private func hitTestItem(point: NSPoint) -> WheelItem? {
        let center = wheelCenter()
        let dist = hypot(point.x - center.x, point.y - center.y)
        cursorAngleRad = atan2(point.y - center.y, point.x - center.x)
        guard dist >= primaryInner - 4 else { return nil }
        let deg = angleDeg(for: point)

        if let gid = expandedGroupID, dist >= secondaryInner - 4 && dist <= secondaryOuter + 14 {
            for slot in secondarySlots(for: gid) {
                if isAngle(deg, insideStart: slot.startDeg, end: slot.endDeg) { return slot.item }
            }
        }
        if dist <= primaryOuter + 12 {
            for slot in primarySlots() {
                if isAngle(deg, insideStart: slot.startDeg, end: slot.endDeg) { return slot.item }
            }
        }
        return nil
    }

    private func updateHover(at point: NSPoint) {
        let hit = hitTestItem(point: point)
        let newID = hit?.id

        if newID != hoveredItemID {
            hoveredItemID = newID
            if let hit {
                selectedAccentColor = hit.family.accentColor
                onHaptic?(.alignment)
            }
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
                    self.updateGlassGeometry()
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
                        self.updateGlassGeometry()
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
        cursorAngleRad = nil
        ensureAnimLoop()
        canvasView.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let center = wheelCenter()
        let dist = hypot(pt.x - center.x, pt.y - center.y)

        // Clicking center hub ALWAYS cancels & hides cleanly (never opens a file picker!)
        if dist < hubRadius {
            onCancelRequested?()
            return
        }
        if case .converting = visualState { return }
        if case .verifying = visualState { return }

        if let hit = hitTestItem(point: pt), !hit.isGroup {
            selectedAccentColor = hit.family.accentColor
            onClickExecute?(hit)
        } else if dist > glassRadius() {
            // Clicking transparent area outside the glass circle dismisses immediately!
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
        cursorAngleRad = nil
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
        let center = wheelCenter()
        let dist = hypot(pt.x - center.x, pt.y - center.y)

        guard !urls.isEmpty else { return false }
        if dist < hubRadius && !primaryItems.isEmpty {
            onCancelRequested?()
            return false
        }
        if let hit = hitTestItem(point: pt), !hit.isGroup {
            selectedAccentColor = hit.family.accentColor
            onDropExecute?(hit, urls)
            return true
        }
        onDragEnteredFiles?(urls)
        return true
    }

    // MARK: - Optical Liquid Glass Overlay Drawing

    fileprivate func drawOverlay(in rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let dark = isDark()
        let shakeX: CGFloat = shakeTime > 0 ? sin(shakeTime * 28.0) * 6.0 * shakeTime : 0
        let center = NSPoint(x: wheelCenter().x + shakeX, y: wheelCenter().y)
        let glassR = glassRadius()
        let scale = reduceMotion ? 1.0 : (0.84 + 0.16 * easeOutBack(bloomProgress))

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -center.x, y: -center.y)

        // 1. Subtle Liquid Glass rim & top caustic specular sheen (lets real NSGlassEffectView shine through!)
        let lensRect = NSRect(x: center.x - glassR, y: center.y - glassR, width: glassR * 2, height: glassR * 2)
        let lensPath = NSBezierPath(ovalIn: lensRect)

        // Very light inner scrim ONLY for legibility — preserves true refraction!
        let scrim = dark
            ? NSColor(srgbRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.28)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.26)
        scrim.setFill()
        lensPath.fill()

        if isDragHighlighted && primaryItems.isEmpty {
            PeelFamily.image.accentColor.withAlphaComponent(0.14).setFill()
            lensPath.fill()
        }

        // Specular crescent highlight along upper-left glass rim
        let sheen = NSBezierPath()
        sheen.appendArc(withCenter: center, radius: glassR - 1.2, startAngle: 25, endAngle: 155, clockwise: false)
        sheen.lineWidth = 1.6
        sheen.lineCapStyle = .round
        NSColor.white.withAlphaComponent(dark ? 0.42 : 0.72).setStroke()
        sheen.stroke()

        // Outer hairline glass bevel
        let rim = isDragHighlighted
            ? PeelFamily.image.accentColor.withAlphaComponent(0.85)
            : (dark ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.10))
        rim.setStroke()
        lensPath.lineWidth = isDragHighlighted ? 1.8 : 0.75
        lensPath.stroke()

        // 2. Top mode & preset glass pill
        drawTopBadge(center: center, glassR: glassR, dark: dark)

        // 3. Wedges (crystal frosted tiles at rest, luminous tint on hover)
        let showWedges: Bool
        switch visualState {
        case .converting, .verifying, .success: showWedges = false
        default: showWedges = true
        }

        if showWedges {
            if primaryItems.isEmpty {
                drawEmptyRing(center: center, dark: dark)
            } else {
                let anyHover = hoveredItemID != nil
                for slot in primarySlots() {
                    let dim = anyHover && hoveredItemID != slot.item.id && expandedGroupID != slot.item.id
                    drawWedge(slot: slot, center: center, dark: dark, alphaScale: dim ? 0.65 : 1.0)
                }
                if let gid = expandedGroupID, fanProgress > 0.02 {
                    for slot in secondarySlots(for: gid) {
                        let animSlot = ArcSlot(
                            item: slot.item,
                            startDeg: slot.startDeg,
                            endDeg: slot.endDeg,
                            innerR: primaryOuter + (slot.innerR - primaryOuter) * fanProgress,
                            outerR: primaryOuter + (slot.outerR - primaryOuter) * fanProgress,
                            isSecondary: true
                        )
                        drawWedge(slot: animSlot, center: center, dark: dark, alphaScale: fanProgress)
                    }
                }
            }
        } else if case .success = visualState {
            let bR = hubRadius + burstProgress * 26.0
            let halo = NSBezierPath(ovalIn: NSRect(x: center.x - bR, y: center.y - bR, width: bR * 2, height: bR * 2))
            PeelTheme.successColor.withAlphaComponent((1.0 - burstProgress) * 0.75).setStroke()
            halo.lineWidth = max(1, 4.5 * (1.0 - burstProgress))
            halo.stroke()
        }

        // 4. Orbiting pointer pip
        if showWedges && !primaryItems.isEmpty, let ang = cursorAngleRad {
            let pipR = hubRadius + 3.0
            let px = center.x + cos(ang) * pipR
            let py = center.y + sin(ang) * pipR
            let pip = NSBezierPath(ovalIn: NSRect(x: px - 3.2, y: py - 3.2, width: 6.4, height: 6.4))
            selectedAccentColor.setFill()
            pip.fill()
        }

        // 5. Center glass hub
        drawHub(center: center, dark: dark)

        ctx.restoreGState()
    }

    private func drawEmptyRing(center: NSPoint, dark: Bool) {
        let previewFamilies: [(PeelFamily, String)] = [
            (.image, "JPG"), (.image, "WEBP"), (.image, "HEIC"),
            (.video, "MP4"), (.audio, "MP3"), (.document, "PDF"),
        ]
        let step = 360.0 / CGFloat(previewFamilies.count)
        let gap: CGFloat = 5.5

        for (idx, pair) in previewFamilies.enumerated() {
            let start = 90.0 - CGFloat(idx) * step - gap / 2.0
            let end = 90.0 - CGFloat(idx + 1) * step + gap / 2.0
            let p = NSBezierPath()
            p.appendArc(withCenter: center, radius: primaryOuter - 2, startAngle: start, endAngle: end, clockwise: true)
            p.appendArc(withCenter: center, radius: primaryInner + 4, startAngle: end, endAngle: start, clockwise: false)
            p.close()

            (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.04)).setFill()
            p.fill()
            (dark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.10)).setStroke()
            p.lineWidth = 0.75
            p.stroke()

            let midRad = ((start + end) / 2.0) * .pi / 180.0
            let lr = (primaryInner + primaryOuter) / 2.0
            let mp = NSPoint(x: center.x + cos(midRad) * lr, y: center.y + sin(midRad) * lr)

            if let sym = NSImage(systemSymbolName: pair.0.symbolName, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                if let styled = sym.withSymbolConfiguration(cfg) {
                    let tinted = tintImage(styled, color: pair.0.accentColor.withAlphaComponent(0.85))
                    tinted.draw(in: NSRect(x: mp.x - 8, y: mp.y + 1, width: 16, height: 16))
                }
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
                .foregroundColor: dark
                    ? NSColor.white.withAlphaComponent(0.72)
                    : NSColor(srgbRed: 0.11, green: 0.11, blue: 0.14, alpha: 0.78),
                .kern: 0.4,
            ]
            let s = pair.1 as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: mp.x - sz.width / 2, y: mp.y - sz.height - 1), withAttributes: attrs)
        }
    }

    private func drawWedge(slot: ArcSlot, center: NSPoint, dark: Bool, alphaScale: CGFloat) {
        let lift = liftMap[slot.item.id] ?? 0
        let outerR = slot.outerR + lift * 8.0
        let innerR = slot.innerR + lift * 1.5
        let famColor = slot.item.family.accentColor

        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: outerR, startAngle: slot.startDeg, endAngle: slot.endDeg, clockwise: true)
        path.appendArc(withCenter: center, radius: innerR, startAngle: slot.endDeg, endAngle: slot.startDeg, clockwise: false)
        path.close()

        // Calm crystal glass at rest — rich translucent tinted glass on hover!
        if lift > 0.05 {
            famColor.withAlphaComponent((0.18 + 0.72 * lift) * alphaScale).setFill()
            path.fill()
        } else {
            (dark ? NSColor.white.withAlphaComponent(0.11 * alphaScale) : NSColor.white.withAlphaComponent(0.46 * alphaScale)).setFill()
            path.fill()
        }

        let strokeColor = lift > 0.35
            ? NSColor.white.withAlphaComponent(0.80 * alphaScale)
            : (dark ? NSColor.white.withAlphaComponent(0.22 * alphaScale) : NSColor.black.withAlphaComponent(0.10 * alphaScale))
        strokeColor.setStroke()
        path.lineWidth = lift > 0.35 ? 1.4 : 0.7
        path.stroke()

        let midRad = ((slot.startDeg + slot.endDeg) / 2.0) * .pi / 180.0
        let labelR = (innerR + outerR) / 2.0
        let midPt = NSPoint(x: center.x + cos(midRad) * labelR, y: center.y + sin(midRad) * labelR)

        let iconColor: NSColor = lift > 0.45 ? .white : famColor
        let textColor: NSColor = lift > 0.45
            ? .white
            : (dark ? NSColor.white.withAlphaComponent(0.92) : NSColor(srgbRed: 0.10, green: 0.10, blue: 0.13, alpha: 0.92))

        if let sym = NSImage(systemSymbolName: slot.item.symbol, accessibilityDescription: slot.item.label) {
            let cfg = NSImage.SymbolConfiguration(pointSize: slot.isSecondary ? 11.5 : 14, weight: .semibold)
            if let styled = sym.withSymbolConfiguration(cfg) {
                let tinted = tintImage(styled, color: iconColor.withAlphaComponent(alphaScale))
                let sz = NSSize(width: slot.isSecondary ? 14 : 18, height: slot.isSecondary ? 14 : 18)
                tinted.draw(in: NSRect(x: midPt.x - sz.width / 2, y: midPt.y + 2, width: sz.width, height: sz.height))
            }
        }

        let str = slot.item.label as NSString
        let font = NSFont.systemFont(ofSize: slot.isSecondary ? 9.5 : 11, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor.withAlphaComponent(alphaScale),
            .kern: 0.35,
        ]
        let sz = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: midPt.x - sz.width / 2, y: midPt.y - sz.height - 1), withAttributes: attrs)
    }

    private func drawHub(center: NSPoint, dark: Bool) {
        let hubRect = NSRect(x: center.x - hubRadius, y: center.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2)
        let hubPath = NSBezierPath(ovalIn: hubRect)
        let bg = dark
            ? NSColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 0.80)
            : NSColor(srgbRed: 0.99, green: 0.99, blue: 0.99, alpha: 0.84)
        bg.setFill()
        hubPath.fill()

        if let thumb = thumbnail, case .ready = visualState, hoveredItemID == nil {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(ovalIn: hubRect.insetBy(dx: 5, dy: 5)).addClip()
            thumb.draw(in: hubRect.insetBy(dx: 5, dy: 5), from: .zero, operation: .sourceOver, fraction: 0.45)
            NSGraphicsContext.restoreGraphicsState()
        }

        let trackColor = dark ? NSColor.white.withAlphaComponent(0.20) : NSColor.black.withAlphaComponent(0.10)
        trackColor.setStroke()
        hubPath.lineWidth = 1.2
        hubPath.stroke()

        var mainText = sourceLabel
        var subText = sourceSublabel
        var textColor: NSColor = dark ? .white : NSColor(srgbRed: 0.10, green: 0.10, blue: 0.13, alpha: 0.94)
        let subColor: NSColor = dark
            ? NSColor.white.withAlphaComponent(0.65)
            : NSColor(srgbRed: 0.15, green: 0.15, blue: 0.19, alpha: 0.65)
        var drawCenterIcon: String? = nil
        var iconTint: NSColor = PeelFamily.image.accentColor

        switch visualState {
        case .idle:
            if primaryItems.isEmpty {
                drawCenterIcon = "tray.and.arrow.down"
                mainText = "DROP FILE"
                subText = "Esc to close"
            }
        case .probing:
            mainText = "PROBE"
            subText = "inspecting…"
            drawSpinningArc(center: center, radius: hubRadius, color: PeelFamily.image.accentColor)
        case .converting(let pct, let speed):
            mainText = "\(Int(pct.rounded()))%"
            subText = speed ?? "encoding"
            drawProgressArc(center: center, radius: hubRadius, fraction: max(0.03, displayedProgress), color: selectedAccentColor)
        case .verifying:
            mainText = "CHECK"
            subText = "verifying…"
            let alpha = 0.45 + 0.55 * (0.5 + 0.5 * sin(pulsePhase))
            drawProgressArc(center: center, radius: hubRadius, fraction: 1.0, color: (dark ? NSColor.white : .labelColor).withAlphaComponent(alpha))
        case .success(let label, let detail):
            drawCenterIcon = "checkmark.seal.fill"
            iconTint = PeelTheme.successColor
            mainText = label
            subText = detail
            textColor = PeelTheme.successColor
            drawProgressArc(center: center, radius: hubRadius, fraction: 1.0, color: PeelTheme.successColor)
        case .failed:
            drawCenterIcon = "xmark.octagon.fill"
            iconTint = PeelTheme.errorColor
            mainText = "BLOCKED"
            subText = "no file written"
            textColor = PeelTheme.errorColor
            drawProgressArc(center: center, radius: hubRadius, fraction: 1.0, color: PeelTheme.errorColor)
        default:
            if let hid = hoveredItemID, let item = allVisibleItems().first(where: { $0.id == hid }) {
                mainText = item.label.replacingOccurrences(of: " ▸", with: "")
                subText = item.subtitle
                textColor = item.family.accentColor
                drawProgressArc(center: center, radius: hubRadius, fraction: 1.0, color: item.family.accentColor.withAlphaComponent(0.92))
            }
        }

        if let symName = drawCenterIcon, let sym = NSImage(systemSymbolName: symName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
            if let styled = sym.withSymbolConfiguration(cfg) {
                let tinted = tintImage(styled, color: iconTint)
                tinted.draw(in: NSRect(x: center.x - 11, y: center.y + 8, width: 22, height: 22))
            }
            let mainFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)
            let mainAttrs: [NSAttributedString.Key: Any] = [.font: mainFont, .foregroundColor: textColor]
            let mSize = (mainText as NSString).size(withAttributes: mainAttrs)
            (mainText as NSString).draw(at: NSPoint(x: center.x - mSize.width / 2, y: center.y - 10), withAttributes: mainAttrs)

            let subFont = NSFont.systemFont(ofSize: 9, weight: .medium)
            let subAttrs: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: subColor]
            let sSize = (subText as NSString).size(withAttributes: subAttrs)
            (subText as NSString).draw(at: NSPoint(x: center.x - sSize.width / 2, y: center.y - 24), withAttributes: subAttrs)
        } else {
            let mainFont = NSFont.monospacedDigitSystemFont(ofSize: mainText.count > 6 ? 11.5 : 16, weight: .bold)
            let mainAttrs: [NSAttributedString.Key: Any] = [.font: mainFont, .foregroundColor: textColor]
            let mSize = (mainText as NSString).size(withAttributes: mainAttrs)
            (mainText as NSString).draw(at: NSPoint(x: center.x - mSize.width / 2, y: center.y), withAttributes: mainAttrs)

            let subFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
            let subAttrs: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: subColor]
            let sSize = (subText as NSString).size(withAttributes: subAttrs)
            (subText as NSString).draw(at: NSPoint(x: center.x - sSize.width / 2, y: center.y - sSize.height - 3), withAttributes: subAttrs)
        }
    }

    private func drawTopBadge(center: NSPoint, glassR: CGFloat, dark: Bool) {
        let label = primaryItems.isEmpty
            ? "PEEL  •  ESC TO CLOSE"
            : "\(mode.rawValue)  •  \(preset.label)  •  ESC"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: dark
                ? NSColor.white.withAlphaComponent(0.88)
                : NSColor(srgbRed: 0.10, green: 0.10, blue: 0.13, alpha: 0.88),
            .kern: 0.6,
        ]
        let sz = (label as NSString).size(withAttributes: attrs)
        let pillW = sz.width + 20
        let pillH: CGFloat = 20
        let maxTop = bounds.height - pillH - 4
        let pillY = min(maxTop, center.y + glassR + 8)
        let rect = NSRect(x: center.x - pillW / 2, y: pillY, width: pillW, height: pillH)
        let pill = NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2)

        (dark ? NSColor.black.withAlphaComponent(0.42) : NSColor.white.withAlphaComponent(0.72)).setFill()
        pill.fill()
        (dark ? NSColor.white.withAlphaComponent(0.24) : NSColor.black.withAlphaComponent(0.12)).setStroke()
        pill.lineWidth = 0.75
        pill.stroke()
        (label as NSString).draw(at: NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2 + 0.5), withAttributes: attrs)
    }

    private func drawProgressArc(center: NSPoint, radius: CGFloat, fraction: CGFloat, color: NSColor) {
        let p = NSBezierPath()
        let end = 90.0 - 360.0 * fraction
        p.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: end, clockwise: true)
        p.lineCapStyle = .round
        p.lineWidth = 3.5
        color.setStroke()
        p.stroke()
    }

    private func drawSpinningArc(center: NSPoint, radius: CGFloat, color: NSColor) {
        let start = (pulsePhase * 55.0).truncatingRemainder(dividingBy: 360)
        let p = NSBezierPath()
        p.appendArc(withCenter: center, radius: radius, startAngle: -start, endAngle: -start - 110, clockwise: true)
        p.lineCapStyle = .round
        p.lineWidth = 3.5
        color.setStroke()
        p.stroke()
    }

    private func easeOutBack(_ t: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.4
        let c3 = c1 + 1
        return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
    }

    private func tintImage(_ image: NSImage, color: NSColor) -> NSImage {
        let out = NSImage(size: image.size)
        out.lockFocus()
        color.set()
        let rect = NSRect(origin: .zero, size: image.size)
        image.draw(in: rect)
        rect.fill(using: .sourceAtop)
        out.unlockFocus()
        return out
    }
}
