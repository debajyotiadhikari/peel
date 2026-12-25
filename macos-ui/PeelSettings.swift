import AppKit
import Foundation
import ServiceManagement

// MARK: - Persisted Settings Store (~/Library/Application Support/Peel/settings.json)

final class PeelSettings: Codable {
    static let shared: PeelSettings = PeelSettings.load()

    static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Peel/settings.json")
    }

    var launchAtLogin: Bool = false
    var appearance: String = "system"     // "system" | "dark" | "light"
    var accent: String = "citrus"         // "citrus" | "system"
    var soundEnabled: Bool = true
    var toastDurationSecs: Double = 4.0

    var shiftConvertEnabled: Bool = true
    var cmdToolsEnabled: Bool = true
    var ctrlActionsEnabled: Bool = true
    var globalHotkeyEnabled: Bool = true
    var dragDwellMs: Double = 90.0
    var typeToFilterEnabled: Bool = true

    var defaultPreset: String = "balanced" // "max" | "balanced" | "compact" | "tiny"
    var showDescriptions: Bool = true
    var keepOriginal: Bool = true
    var replaceOriginalTrash: Bool = false
    var terminalApp: String = "Terminal"   // "Terminal" | "iTerm" | "Ghostty" | "Warp" | "Kitty"

    // User-customizable primary ring pinned formats per family
    var pinnedImages: [String] = ["jpg", "png", "webp", "heic", "tiff", "pdf"]
    var pinnedVideos: [String] = ["h265", "webm", "av1", "mov", "mkv", "mp4"]
    var pinnedAudios: [String] = ["mp3", "m4a", "wav", "flac", "opus", "aac"]
    var pinnedDocuments: [String] = ["pdf", "docx", "rtf", "txt", "html", "odt"]

    var onChanged: (() -> Void)?

    enum CodingKeys: String, CodingKey {
        case launchAtLogin, appearance, accent, soundEnabled, toastDurationSecs
        case shiftConvertEnabled, cmdToolsEnabled, ctrlActionsEnabled, globalHotkeyEnabled
        case dragDwellMs, typeToFilterEnabled, defaultPreset, showDescriptions, keepOriginal
        case replaceOriginalTrash, terminalApp
        case pinnedImages, pinnedVideos, pinnedAudios, pinnedDocuments
    }

    func save() {
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) {
            try? data.write(to: url, options: .atomic)
        }
        if #available(macOS 13.0, *) {
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Ignore if running outside /Applications during local dev
            }
        }
        onChanged?()
    }

    func reset() {
        let fresh = PeelSettings()
        launchAtLogin = fresh.launchAtLogin
        appearance = fresh.appearance
        accent = fresh.accent
        soundEnabled = fresh.soundEnabled
        toastDurationSecs = fresh.toastDurationSecs
        shiftConvertEnabled = fresh.shiftConvertEnabled
        cmdToolsEnabled = fresh.cmdToolsEnabled
        ctrlActionsEnabled = fresh.ctrlActionsEnabled
        globalHotkeyEnabled = fresh.globalHotkeyEnabled
        dragDwellMs = fresh.dragDwellMs
        typeToFilterEnabled = fresh.typeToFilterEnabled
        defaultPreset = fresh.defaultPreset
        showDescriptions = fresh.showDescriptions
        keepOriginal = fresh.keepOriginal
        replaceOriginalTrash = fresh.replaceOriginalTrash
        terminalApp = fresh.terminalApp
        pinnedImages = fresh.pinnedImages
        pinnedVideos = fresh.pinnedVideos
        pinnedAudios = fresh.pinnedAudios
        pinnedDocuments = fresh.pinnedDocuments
        save()
    }

    static func load() -> PeelSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(PeelSettings.self, from: data)
        else {
            return PeelSettings()
        }
        if !decoded.pinnedVideos.contains("h265") {
            decoded.pinnedVideos.insert("h265", at: 0)
        }
        if !decoded.pinnedVideos.contains("webm") {
            decoded.pinnedVideos.insert("webm", at: min(1, decoded.pinnedVideos.count))
        }
        return decoded
    }
}

// MARK: - Native macOS Settings Window (`⌘,`)

@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    private let settings = PeelSettings.shared
    private var tabView: NSTabView!
    private var doctorChecks: [DoctorCheckItem] = []
    private var onShutDown: (() -> Void)?

    private let tabSpecs: [(id: String, title: String, symbol: String)] = [
        ("general",  "General",  "gearshape"),
        ("triggers", "Triggers", "cursorarrow.click.2"),
        ("formats",  "Formats",  "circle.grid.cross"),
        ("engines",  "Engines",  "cpu"),
        ("about",    "About",    "info.circle"),
    ]

    convenience init(doctorChecks: [DoctorCheckItem], onShutDown: @escaping () -> Void) {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 390),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Peel Settings"
        win.toolbarStyle = .preference
        win.isReleasedWhenClosed = false
        win.center()
        self.init(window: win)
        self.doctorChecks = doctorChecks
        self.onShutDown = onShutDown
        setupUI()
    }

    func updateDoctor(_ checks: [DoctorCheckItem]) {
        doctorChecks = checks
        if let idx = tabView.indexOfTabViewItem(withIdentifier: "engines") as Int?, idx != NSNotFound {
            tabView.tabViewItem(at: idx).view = buildEnginesTab()
        }
    }

    private func setupUI() {
        guard let win = window else { return }

        let toolbar = NSToolbar(identifier: "PeelSettingsToolbar")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
        toolbar.selectedItemIdentifier = NSToolbarItem.Identifier("general")
        win.toolbar = toolbar

        tabView = NSTabView(frame: NSRect(x: 0, y: 0, width: 540, height: 390))
        tabView.tabViewType = .noTabsNoBorder

        for spec in tabSpecs {
            let item = NSTabViewItem(identifier: spec.id)
            item.label = spec.title
            item.view = buildTab(id: spec.id)
            tabView.addTabViewItem(item)
        }
        tabView.selectTabViewItem(withIdentifier: "general")
        win.contentView = tabView
    }

    private func buildTab(id: String) -> NSView {
        switch id {
        case "general":  return buildGeneralTab()
        case "triggers": return buildTriggersTab()
        case "formats":  return buildFormatsTab()
        case "engines":  return buildEnginesTab()
        case "about":    return buildAboutTab()
        default:         return NSView()
        }
    }

    // MARK: - Toolbar Delegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        tabSpecs.map { NSToolbarItem.Identifier($0.id) }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let spec = tabSpecs.first(where: { $0.id == id.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = spec.title
        item.image = NSImage(systemSymbolName: spec.symbol, accessibilityDescription: spec.title)
        item.target = self
        item.action = #selector(selectTab(_:))
        return item
    }

    @objc private func selectTab(_ sender: NSToolbarItem) {
        tabView.selectTabViewItem(withIdentifier: sender.itemIdentifier.rawValue)
    }

    // MARK: - Tab Builders (Pure Native AppKit Controls)

    private func makeContainer() -> NSView {
        NSView(frame: NSRect(x: 0, y: 0, width: 540, height: 390))
    }

    private func makeLabel(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat = 170, align: NSTextAlignment = .right, bold: Bool = false, muted: Bool = false) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.frame = NSRect(x: x, y: y, width: w, height: 20)
        lbl.alignment = align
        lbl.font = bold ? .systemFont(ofSize: 13, weight: .semibold) : .systemFont(ofSize: 12.5)
        lbl.textColor = muted ? .secondaryLabelColor : .labelColor
        return lbl
    }

    private func buildGeneralTab() -> NSView {
        let v = makeContainer()

        v.addSubview(makeLabel("Appearance:", x: 40, y: 316))
        let appPop = NSPopUpButton(frame: NSRect(x: 222, y: 313, width: 190, height: 26))
        appPop.addItems(withTitles: ["Match macOS System", "Dark Graphite", "Light Frosted"])
        appPop.selectItem(at: settings.appearance == "dark" ? 1 : (settings.appearance == "light" ? 2 : 0))
        appPop.target = self
        appPop.action = #selector(changeAppearance(_:))
        v.addSubview(appPop)

        v.addSubview(makeLabel("Accent Color:", x: 40, y: 278))
        let accPop = NSPopUpButton(frame: NSRect(x: 222, y: 275, width: 190, height: 26))
        accPop.addItems(withTitles: ["Citrus Amber", "macOS System Accent"])
        accPop.selectItem(at: settings.accent == "system" ? 1 : 0)
        accPop.target = self
        accPop.action = #selector(changeAccent(_:))
        v.addSubview(accPop)

        v.addSubview(makeLabel("Default Quality:", x: 40, y: 240))
        let prePop = NSPopUpButton(frame: NSRect(x: 222, y: 237, width: 190, height: 26))
        prePop.addItems(withTitles: ["High Quality", "Balanced (Default)", "Small", "Tiny"])
        let idx: Int
        switch settings.defaultPreset {
        case "max": idx = 0
        case "compact": idx = 2
        case "tiny": idx = 3
        default: idx = 1
        }
        prePop.selectItem(at: idx)
        prePop.target = self
        prePop.action = #selector(changePreset(_:))
        v.addSubview(prePop)

        let sep = NSBox(frame: NSRect(x: 40, y: 214, width: 460, height: 1))
        sep.boxType = .separator
        v.addSubview(sep)

        let loginCB = makeCheck("Launch Peel silently at login (menu bar only)", x: 160, y: 180, on: settings.launchAtLogin, action: #selector(toggleLogin(_:)))
        let soundCB = makeCheck("Play subtle native sound cues", x: 160, y: 150, on: settings.soundEnabled, action: #selector(toggleSound(_:)))
        let descCB  = makeCheck("Show format descriptions inside wheel hub", x: 160, y: 120, on: settings.showDescriptions, action: #selector(toggleDesc(_:)))
        let typeCB  = makeCheck("Enable Type-to-Peel keyboard filter", x: 160, y: 90, on: settings.typeToFilterEnabled, action: #selector(toggleTypeFilter(_:)))
        let keepCB  = makeCheck("Move original to Trash after verified save (recoverable)", x: 140, y: 66, on: settings.replaceOriginalTrash, action: #selector(toggleReplaceTrash(_:)))
        [loginCB, soundCB, descCB, typeCB, keepCB].forEach { v.addSubview($0) }

        v.addSubview(makeLabel("Terminal App:", x: 40, y: 30))
        let termPop = NSPopUpButton(frame: NSRect(x: 222, y: 27, width: 190, height: 26))
        let terms = ["Terminal", "iTerm", "Ghostty", "Warp", "Kitty"]
        termPop.addItems(withTitles: terms)
        termPop.selectItem(at: terms.firstIndex(of: settings.terminalApp) ?? 0)
        termPop.target = self
        termPop.action = #selector(changeTerminal(_:))
        v.addSubview(termPop)

        return v
    }

    private func buildTriggersTab() -> NSView {
        let v = makeContainer()

        v.addSubview(makeLabel("Finder Right-Click:", x: 24, y: 318, w: 160))
        let rcNote = makeLabel("Active via Quick Actions / Services (no hacks!)", x: 196, y: 318, w: 300, align: .left, muted: false)
        rcNote.textColor = PeelTheme.successColor
        v.addSubview(rcNote)
        let rcBtn = NSButton(title: "Keyboard Shortcuts…", target: self, action: #selector(openServicesShortcuts))
        rcBtn.bezelStyle = .rounded
        rcBtn.controlSize = .small
        rcBtn.frame = NSRect(x: 196, y: 290, width: 155, height: 22)
        v.addSubview(rcBtn)

        let sep1 = NSBox(frame: NSRect(x: 40, y: 274, width: 460, height: 1))
        sep1.boxType = .separator
        v.addSubview(sep1)

        let hkCB = makeCheck("Global shortcut on Finder selection:  ⌃⌥Space", x: 70, y: 240, on: settings.globalHotkeyEnabled, action: #selector(toggleHotkey(_:)))
        let sCB  = makeCheck("Shift + Drag file(s)  →  Convert Wheel", x: 70, y: 208, on: settings.shiftConvertEnabled, action: #selector(toggleShift(_:)))
        let cCB  = makeCheck("Cmd + Drag file(s)    →  Tools Wheel", x: 70, y: 180, on: settings.cmdToolsEnabled, action: #selector(toggleCmd(_:)))
        let ctCB = makeCheck("Ctrl + Drag file(s)   →  Actions Wheel", x: 70, y: 152, on: settings.ctrlActionsEnabled, action: #selector(toggleCtrl(_:)))
        [hkCB, sCB, cCB, ctCB].forEach { v.addSubview($0) }

        v.addSubview(makeLabel("Drag dwell delay:", x: 24, y: 112, w: 160))
        let slider = NSSlider(value: settings.dragDwellMs, minValue: 40, maxValue: 250, target: self, action: #selector(changeDwell(_:)))
        slider.frame = NSRect(x: 196, y: 112, width: 200, height: 20)
        v.addSubview(slider)
        v.addSubview(makeLabel("\(Int(settings.dragDwellMs)) ms", x: 404, y: 112, w: 60, align: .left, muted: true))

        let trusted = AXIsProcessTrusted()
        v.addSubview(makeLabel("Accessibility:", x: 24, y: 62, w: 160))
        let axLbl = makeLabel(trusted ? "Granted — Global drag wheels ready" : "Needed for Shift/Cmd/Ctrl + Drag", x: 196, y: 62, w: 220, align: .left)
        axLbl.textColor = trusted ? PeelTheme.successColor : PeelFamily.image.accentColor
        v.addSubview(axLbl)
        if !trusted {
            let openAx = NSButton(title: "Open Settings…", target: self, action: #selector(openAccessibility))
            openAx.bezelStyle = .rounded
            openAx.controlSize = .small
            openAx.frame = NSRect(x: 196, y: 34, width: 125, height: 22)
            v.addSubview(openAx)
        }

        return v
    }

    private func buildFormatsTab() -> NSView {
        let v = makeContainer()
        let intro = makeLabel("Peel supports 37 verified formats (300+ pairs). Enter comma-separated favorites shown directly on the primary wheel — everything else sits under MORE ▸.", x: 34, y: 316, w: 472, align: .left, muted: true)
        intro.lineBreakMode = .byWordWrapping
        intro.frame = NSRect(x: 34, y: 306, width: 472, height: 38)
        v.addSubview(intro)

        let rows: [(String, String, Selector)] = [
            ("Images:",    settings.pinnedImages.joined(separator: ", "),    #selector(savePinnedImages(_:))),
            ("Video:",     settings.pinnedVideos.joined(separator: ", "),    #selector(savePinnedVideos(_:))),
            ("Audio:",     settings.pinnedAudios.joined(separator: ", "),    #selector(savePinnedAudios(_:))),
            ("Documents:", settings.pinnedDocuments.joined(separator: ", "), #selector(savePinnedDocs(_:))),
        ]
        for (i, row) in rows.enumerated() {
            let y = 250 - CGFloat(i) * 46
            v.addSubview(makeLabel(row.0, x: 20, y: y, w: 100))
            let tf = NSTextField(string: row.1)
            tf.frame = NSRect(x: 130, y: y - 1, width: 370, height: 24)
            tf.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
            tf.target = self
            tf.action = row.2
            v.addSubview(tf)
        }

        let tip = makeLabel("Tip: Press Return after editing a row to save instantly.", x: 130, y: 60, w: 370, align: .left, muted: true)
        v.addSubview(tip)
        return v
    }

    private func buildEnginesTab() -> NSView {
        let v = makeContainer()
        v.addSubview(makeLabel("Local Conversion Engines", x: 34, y: 322, w: 300, align: .left, bold: true))

        var y: CGFloat = 282
        let checks = doctorChecks.isEmpty ? [] : doctorChecks
        for c in checks {
            let dot = NSTextField(labelWithString: c.ok ? "●" : "○")
            dot.textColor = c.ok ? PeelTheme.successColor : PeelTheme.errorColor
            dot.frame = NSRect(x: 34, y: y, width: 16, height: 18)
            v.addSubview(dot)

            let name = NSTextField(labelWithString: c.name.replacingOccurrences(of: "/usr/bin/", with: ""))
            name.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            name.frame = NSRect(x: 56, y: y, width: 110, height: 18)
            v.addSubview(name)

            let detail = NSTextField(labelWithString: c.detail)
            detail.font = .systemFont(ofSize: 11)
            detail.textColor = .secondaryLabelColor
            detail.lineBreakMode = .byTruncatingTail
            detail.frame = NSRect(x: 170, y: y, width: 334, height: 18)
            v.addSubview(detail)
            y -= 28
        }

        let copyBrew = NSButton(title: "Copy brew install Command", target: self, action: #selector(copyBrewCmd))
        copyBrew.bezelStyle = .rounded
        copyBrew.frame = NSRect(x: 34, y: 50, width: 210, height: 26)
        v.addSubview(copyBrew)
        return v
    }

    private func buildAboutTab() -> NSView {
        let v = makeContainer()

        let iconView = NSImageView(frame: NSRect(x: 230, y: 262, width: 80, height: 80))
        iconView.image = NSApp.applicationIconImage
        v.addSubview(iconView)

        v.addSubview(makeLabel("Peel  v2.0.0", x: 100, y: 226, w: 340, align: .center, bold: true))
        v.addSubview(makeLabel("100% local, zero-trust file converter for macOS (MIT License)", x: 60, y: 202, w: 420, align: .center, muted: true))

        let ghBtn = NSButton(title: "Open GitHub Repository", target: self, action: #selector(openGitHub))
        ghBtn.bezelStyle = .rounded
        ghBtn.frame = NSRect(x: 170, y: 152, width: 200, height: 26)
        v.addSubview(ghBtn)

        let resetBtn = NSButton(title: "Reset Settings", target: self, action: #selector(resetSettings))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame = NSRect(x: 120, y: 106, width: 140, height: 26)
        v.addSubview(resetBtn)

        let shutBtn = NSButton(title: "Shut Down Peel", target: self, action: #selector(shutDownClick))
        shutBtn.bezelStyle = .rounded
        shutBtn.contentTintColor = .systemRed
        shutBtn.frame = NSRect(x: 280, y: 106, width: 140, height: 26)
        v.addSubview(shutBtn)

        return v
    }

    private func makeCheck(_ title: String, x: CGFloat, y: CGFloat, on: Bool, action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: action)
        b.state = on ? .on : .off
        b.frame = NSRect(x: x, y: y, width: 380, height: 20)
        return b
    }

    // MARK: - Actions

    @objc private func changeAppearance(_ s: NSPopUpButton) {
        settings.appearance = s.indexOfSelectedItem == 1 ? "dark" : (s.indexOfSelectedItem == 2 ? "light" : "system")
        settings.save()
    }
    @objc private func changeAccent(_ s: NSPopUpButton) {
        settings.accent = s.indexOfSelectedItem == 1 ? "system" : "citrus"
        settings.save()
    }
    @objc private func changePreset(_ s: NSPopUpButton) {
        settings.defaultPreset = ["max", "balanced", "compact", "tiny"][min(3, max(0, s.indexOfSelectedItem))]
        settings.save()
    }
    @objc private func toggleLogin(_ s: NSButton) { settings.launchAtLogin = (s.state == .on); settings.save() }
    @objc private func toggleSound(_ s: NSButton) { settings.soundEnabled = (s.state == .on); settings.save() }
    @objc private func toggleDesc(_ s: NSButton) { settings.showDescriptions = (s.state == .on); settings.save() }
    @objc private func toggleTypeFilter(_ s: NSButton) { settings.typeToFilterEnabled = (s.state == .on); settings.save() }
    @objc private func toggleKeepOrig(_ s: NSButton) { settings.keepOriginal = (s.state == .on); settings.save() }
    @objc private func toggleReplaceTrash(_ s: NSButton) { settings.replaceOriginalTrash = (s.state == .on); settings.save() }
    @objc private func changeTerminal(_ s: NSPopUpButton) {
        let terms = ["Terminal", "iTerm", "Ghostty", "Warp", "Kitty"]
        settings.terminalApp = terms[min(terms.count - 1, max(0, s.indexOfSelectedItem))]
        settings.save()
    }
    @objc private func toggleHotkey(_ s: NSButton) { settings.globalHotkeyEnabled = (s.state == .on); settings.save() }
    @objc private func toggleShift(_ s: NSButton) { settings.shiftConvertEnabled = (s.state == .on); settings.save() }
    @objc private func toggleCmd(_ s: NSButton) { settings.cmdToolsEnabled = (s.state == .on); settings.save() }
    @objc private func toggleCtrl(_ s: NSButton) { settings.ctrlActionsEnabled = (s.state == .on); settings.save() }
    @objc private func changeDwell(_ s: NSSlider) { settings.dragDwellMs = s.doubleValue; settings.save() }

    private func parseCSV(_ s: String) -> [String] {
        s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    }
    @objc private func savePinnedImages(_ s: NSTextField) { settings.pinnedImages = parseCSV(s.stringValue); settings.save() }
    @objc private func savePinnedVideos(_ s: NSTextField) { settings.pinnedVideos = parseCSV(s.stringValue); settings.save() }
    @objc private func savePinnedAudios(_ s: NSTextField) { settings.pinnedAudios = parseCSV(s.stringValue); settings.save() }
    @objc private func savePinnedDocs(_ s: NSTextField)   { settings.pinnedDocuments = parseCSV(s.stringValue); settings.save() }

    @objc private func openAccessibility() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(u)
        }
    }
    @objc private func openServicesShortcuts() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts") {
            NSWorkspace.shared.open(u)
        }
    }
    @objc private func copyBrewCmd() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("brew install ffmpeg webp exiftool", forType: .string)
    }
    @objc private func openGitHub() {
        if let u = URL(string: "https://github.com/debajyotiadhikari/peel") {
            NSWorkspace.shared.open(u)
        }
    }
    @objc private func resetSettings() {
        settings.reset()
        tabView.tabViewItem(at: 0).view = buildGeneralTab()
        tabView.tabViewItem(at: 1).view = buildTriggersTab()
        tabView.tabViewItem(at: 2).view = buildFormatsTab()
    }
    @objc private func shutDownClick() {
        window?.orderOut(nil)
        onShutDown?()
    }
}
