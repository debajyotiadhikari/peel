import AppKit
import Foundation

// MARK: - Semantic Design Tokens ("Optical Glass & Liquid Citrus")

enum PeelFamily: String {
    case image, video, audio, document, subtitle, archive, tool, action

    var accentColor: NSColor {
        switch self {
        case .image:    return NSColor(srgbRed: 1.00, green: 0.62, blue: 0.04, alpha: 1.0) // Solar Tangerine #FF9F0A
        case .video:    return NSColor(srgbRed: 1.00, green: 0.37, blue: 0.23, alpha: 1.0) // Coral Vermilion #FF5E3A
        case .audio:    return NSColor(srgbRed: 0.49, green: 0.42, blue: 1.00, alpha: 1.0) // Iris Indigo     #7C6BFF
        case .document: return NSColor(srgbRed: 1.00, green: 0.23, blue: 0.36, alpha: 1.0) // Crimson Seal    #FF3B5C
        case .subtitle: return NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0) // Mint Signal     #30D158
        case .archive:  return NSColor(srgbRed: 1.00, green: 0.84, blue: 0.04, alpha: 1.0) // Amber Brass     #FFD60A
        case .tool:     return NSColor(srgbRed: 0.35, green: 0.78, blue: 0.98, alpha: 1.0) // Optical Cyan    #5AC8FA
        case .action:   return NSColor(srgbRed: 0.75, green: 0.45, blue: 1.00, alpha: 1.0) // Prism Violet    #BF73FF
        }
    }

    var symbolName: String {
        switch self {
        case .image:    return "photo.fill"
        case .video:    return "film.fill"
        case .audio:    return "waveform"
        case .document: return "doc.richtext.fill"
        case .subtitle: return "captions.bubble.fill"
        case .archive:  return "archivebox.fill"
        case .tool:     return "wrench.and.screwdriver.fill"
        case .action:   return "bolt.fill"
        }
    }

    var displayName: String {
        rawValue.uppercased()
    }
}

struct WheelItem: Identifiable, Equatable {
    let id: String
    let label: String
    let subtitle: String
    let symbol: String
    let family: PeelFamily
    let children: [WheelItem]
    let actionKind: WheelActionKind

    var isGroup: Bool { !children.isEmpty }

    static func == (lhs: WheelItem, rhs: WheelItem) -> Bool {
        lhs.id == rhs.id
    }
}

enum WheelActionKind: Equatable {
    case convert(format: String)
    case group
    case shrinkSheet
    case compress(preset: PeelPreset)
    case stripMetadata
    case mergePDF
    case splitPDF
    case readQR
    case makeArchive(format: String)
    case airdrop
    case shelf
    case copyPath
    case openTerminal
    case quickLook
}

enum WheelMode: String {
    case convert = "CONVERT"
    case tools = "TOOLS"
    case actions = "ACTIONS"

    var badgeColor: NSColor {
        switch self {
        case .convert: return PeelFamily.image.accentColor
        case .tools:   return PeelFamily.tool.accentColor
        case .actions: return PeelFamily.action.accentColor
        }
    }
}

enum PeelThemeMode: String {
    case obsidianDark = "obsidian"
    case lightFrosted = "light"
    case matchSystem = "system"
}

enum PeelPreset: String, CaseIterable {
    case max = "max"
    case balanced = "balanced"
    case compact = "compact"
    case tiny = "tiny"

    var label: String {
        switch self {
        case .max:      return "HIGH"
        case .balanced: return "BALANCED"
        case .compact:  return "SMALL"
        case .tiny:     return "TINY"
        }
    }

    func next() -> PeelPreset {
        switch self {
        case .max:      return .balanced
        case .balanced: return .compact
        case .compact:  return .tiny
        case .tiny:     return .max
        }
    }
}

enum PeelTheme {
    static let successColor = NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0)
    static let errorColor = NSColor(srgbRed: 1.00, green: 0.27, blue: 0.23, alpha: 1.0)

    static func family(for format: String) -> PeelFamily {
        switch format.lowercased() {
        case "jpg", "jpeg", "png", "heic", "webp", "tiff", "bmp", "gif":                                 return .image
        case "mp4", "h265", "av1", "prores", "mov", "mkv", "avi", "wmv", "webm", "m4v", "flv", "ts", "3gp": return .video
        case "mp3", "m4a", "alac", "wav", "flac", "ogg", "opus", "aiff", "aac", "wma":                  return .audio
        case "pdf", "docx", "rtf", "txt", "html", "odt":                            return .document
        case "srt", "vtt":                                                           return .subtitle
        case "zip", "tar", "tar.gz", "targz":                                       return .archive
        default:                                                                     return .tool
        }
    }

    static func subtitle(for format: String) -> String {
        switch format.lowercased() {
        case "jpg":    return "universal photo"
        case "png":    return "lossless + alpha"
        case "heic":   return "apple • compact"
        case "webp":   return "web • smaller"
        case "tiff":   return "print lossless"
        case "bmp":    return "raw bitmap"
        case "gif":    return "animated loop"
        case "mp4":    return "h.264 • universal"
        case "h265":   return "hevc • ~50% smaller"
        case "av1":    return "av1 • smallest modern"
        case "prores": return "prores 422 • editing"
        case "mov":    return "quicktime"
        case "mkv":    return "flexible container"
        case "avi":    return "legacy video"
        case "wmv":    return "windows media"
        case "webm":   return "vp9 • web"
        case "m4v":    return "apple video"
        case "flv":    return "flash video"
        case "ts":     return "mpeg transport"
        case "3gp":    return "mobile video"
        case "mp3":    return "universal audio"
        case "m4a":    return "aac • apple"
        case "alac":   return "apple lossless"
        case "wav":    return "uncompressed"
        case "flac":   return "lossless audio"
        case "ogg":    return "vorbis audio"
        case "opus":   return "tiny • voice"
        case "aiff":   return "studio pcm"
        case "aac":    return "raw adts audio"
        case "wma":    return "windows audio"
        case "pdf":    return "document"
        case "docx":   return "word document"
        case "rtf":    return "rich text"
        case "txt":    return "plain text"
        case "html":   return "web page"
        case "odt":    return "opendocument"
        case "srt":    return "subrip cues"
        case "vtt":    return "web subtitles"
        case "zip":    return "zip archive"
        case "tar":    return "tar archive"
        case "tar.gz": return "gzip tar"
        default:       return "verified"
        }
    }

    static func buildShrinkGroupItem(label: String = "SHRINK…", family: PeelFamily = .subtitle) -> WheelItem {
        WheelItem(
            id: "tool:shrinksheet",
            label: label,
            subtitle: "choose % & quality",
            symbol: "slider.horizontal.3",
            family: family,
            children: [],
            actionKind: .shrinkSheet
        )
    }

    static func canCompress(sourceFormats: [String]) -> Bool {
        let compressible: Set<String> = [
            "jpg", "jpeg", "png", "heic", "webp", "tiff", "pdf",
            "mp4", "h265", "av1", "mov", "mkv", "webm", "avi", "wmv", "m4v", "flv", "ts", "3gp",
            "mp3", "m4a", "ogg", "opus", "aac", "wma",
        ]
        return !sourceFormats.isEmpty && sourceFormats.allSatisfy { compressible.contains($0.lowercased()) }
    }

    /// Adaptive dual-ring layout: honors user's pinned favorites from Settings,
    /// surfaces a 1-click SHRINK compressor wedge for images/video/audio/PDF,
    /// and collapses overflow formats cleanly under `MORE ▸`.
    static func buildConvertItems(formats: [String], pinned: [String] = [], sourceFormats: [String] = [], fileCount: Int = 1) -> [WheelItem] {
        let makeItem: (String) -> WheelItem = { fmt in
            let fam = family(for: fmt)
            return WheelItem(
                id: "fmt:\(fmt)",
                label: fmt.uppercased(),
                subtitle: subtitle(for: fmt),
                symbol: fam.symbolName,
                family: fam,
                children: [],
                actionKind: .convert(format: fmt)
            )
        }

        // Special smart wheel for PDF files (compress with quality fan-out, merge/split, strip metadata, zip)
        if !sourceFormats.isEmpty && sourceFormats.allSatisfy({ $0.lowercased() == "pdf" }) {
            var pdfItems: [WheelItem] = [
                buildShrinkGroupItem(label: "COMPRESS ▸", family: .document),
                WheelItem(
                    id: "tool:strip", label: "CLEAN", subtitle: "strip metadata",
                    symbol: "eye.slash.fill", family: .tool, children: [], actionKind: .stripMetadata
                ),
                WheelItem(
                    id: "tool:zip", label: "ZIP", subtitle: "pack archive",
                    symbol: "archivebox.fill", family: .archive, children: [], actionKind: .makeArchive(format: "zip")
                ),
            ]
            if fileCount >= 2 {
                pdfItems.insert(WheelItem(
                    id: "tool:mergepdf", label: "MERGE", subtitle: "combine PDFs",
                    symbol: "doc.on.doc.fill", family: .document, children: [], actionKind: .mergePDF
                ), at: 1)
            } else {
                pdfItems.insert(WheelItem(
                    id: "tool:splitpdf", label: "SPLIT", subtitle: "pages to PDFs",
                    symbol: "scissors", family: .document, children: [], actionKind: .splitPDF
                ), at: 1)
            }
            return pdfItems
        }

        // Build primary SHRINK ▸ quality fan-out wedge when source is compressible (image/video/audio)
        var head: [WheelItem] = []
        if canCompress(sourceFormats: sourceFormats) {
            head.append(buildShrinkGroupItem())
        }

        if formats.count + head.count <= 8 {
            return head + formats.map(makeItem)
        }

        let ordered: [String]
        if !pinned.isEmpty {
            let favs = pinned.filter { formats.contains($0) }
            let rest = formats.filter { !favs.contains($0) }
            ordered = favs + rest
        } else {
            ordered = formats
        }

        let maxDirect = max(4, 6 - head.count)
        let topDirect = Array(ordered.prefix(maxDirect)).map(makeItem)
        let overflow = Array(ordered.dropFirst(maxDirect))
        if overflow.isEmpty {
            return head + topDirect
        }
        // Keep every fan-out arc <= 8 items so wedges stay wide & legible (never 27px collisions!)
        var videoOverflow: [WheelItem] = []
        var audioOverflow: [WheelItem] = []
        var otherOverflow: [WheelItem] = []
        for fmt in overflow {
            let item = makeItem(fmt)
            switch item.family {
            case .video: videoOverflow.append(item)
            case .audio: audioOverflow.append(item)
            default:     otherOverflow.append(item)
            }
        }

        var groups: [WheelItem] = []
        if !videoOverflow.isEmpty {
            groups.append(WheelItem(
                id: "group:video", label: "VIDEO ▸", subtitle: "\(videoOverflow.count) formats",
                symbol: "film.fill", family: .video, children: Array(videoOverflow.prefix(8)), actionKind: .group
            ))
        }
        if !audioOverflow.isEmpty {
            groups.append(WheelItem(
                id: "group:audio", label: "AUDIO ▸", subtitle: "\(audioOverflow.count) formats",
                symbol: "waveform", family: .audio, children: Array(audioOverflow.prefix(8)), actionKind: .group
            ))
        }
        if !otherOverflow.isEmpty {
            groups.append(WheelItem(
                id: "group:other", label: "MORE ▸", subtitle: "\(otherOverflow.count) formats",
                symbol: "ellipsis.circle.fill", family: .tool, children: Array(otherOverflow.prefix(8)), actionKind: .group
            ))
        }
        return head + topDirect + groups
    }

    static func buildToolsItems(urls: [URL], sourceFormats: [String]) -> [WheelItem] {
        var items: [WheelItem] = []
        let allPDF = !sourceFormats.isEmpty && sourceFormats.allSatisfy { $0 == "pdf" }
        let hasImage = sourceFormats.contains { family(for: $0) == .image }
        let canCompress = Self.canCompress(sourceFormats: sourceFormats)

        if canCompress && !sourceFormats.isEmpty {
            items.append(buildShrinkGroupItem())
        }
        if !sourceFormats.isEmpty {
            items.append(WheelItem(
                id: "tool:strip", label: "CLEAN", subtitle: "strip metadata",
                symbol: "eye.slash.fill", family: .tool, children: [], actionKind: .stripMetadata
            ))
        }
        if allPDF && urls.count >= 2 {
            items.append(WheelItem(
                id: "tool:mergepdf", label: "MERGE", subtitle: "combine PDFs",
                symbol: "doc.on.doc.fill", family: .document, children: [], actionKind: .mergePDF
            ))
        }
        if allPDF && urls.count == 1 {
            items.append(WheelItem(
                id: "tool:splitpdf", label: "SPLIT", subtitle: "pages to PDFs",
                symbol: "scissors", family: .document, children: [], actionKind: .splitPDF
            ))
        }
        if hasImage && urls.count == 1 {
            items.append(WheelItem(
                id: "tool:qr", label: "SCAN QR", subtitle: "read & copy",
                symbol: "qrcode.viewfinder", family: .subtitle, children: [], actionKind: .readQR
            ))
        }
        items.append(WheelItem(
            id: "tool:zip", label: "ZIP", subtitle: "pack archive",
            symbol: "archivebox.fill", family: .archive, children: [], actionKind: .makeArchive(format: "zip")
        ))
        items.append(WheelItem(
            id: "tool:targz", label: "TAR.GZ", subtitle: "gzip archive",
            symbol: "shippingbox.fill", family: .archive, children: [], actionKind: .makeArchive(format: "targz")
        ))
        return items
    }

    static func buildActionItems() -> [WheelItem] {
        [
            WheelItem(id: "act:airdrop", label: "AIRDROP", subtitle: "share nearby",
                      symbol: "airplayaudio", family: .tool, children: [], actionKind: .airdrop),
            WheelItem(id: "act:shelf", label: "SHELF", subtitle: "stash file",
                      symbol: "tray.and.arrow.down.fill", family: .image, children: [], actionKind: .shelf),
            WheelItem(id: "act:copypath", label: "PATH", subtitle: "copy posix",
                      symbol: "doc.on.clipboard", family: .subtitle, children: [], actionKind: .copyPath),
            WheelItem(id: "act:terminal", label: "TERM", subtitle: "open shell",
                      symbol: "terminal.fill", family: .archive, children: [], actionKind: .openTerminal),
            WheelItem(id: "act:quicklook", label: "PREVIEW", subtitle: "quick look",
                      symbol: "eye.fill", family: .action, children: [], actionKind: .quickLook),
        ]
    }

    /// Vector template silhouette of the 3-ribbon spiral peel for NSStatusBar.
    static func menuBarTemplateImage() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            NSColor.black.setFill()
            for startDeg in [96.0, 216.0, 336.0] {
                let p = NSBezierPath()
                p.appendArc(withCenter: center, radius: 7.4, startAngle: startDeg, endAngle: startDeg + 96, clockwise: false)
                p.appendArc(withCenter: center, radius: 3.6, startAngle: startDeg + 96, endAngle: startDeg, clockwise: true)
                p.close()
                p.fill()
            }
            let dot = NSBezierPath(ovalIn: NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3.0, height: 3.0))
            dot.fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    static func playSound(_ name: String, enabled: Bool) {
        guard enabled else { return }
        if let s = NSSound(named: NSSound.Name(name)) {
            s.volume = 0.22
            s.play()
        }
    }

    static func isDarkAppearance(mode: PeelThemeMode) -> Bool {
        switch mode {
        case .obsidianDark:
            return true
        case .lightFrosted:
            return false
        case .matchSystem:
            let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua
        }
    }

    static func formatBytes(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func relativeSavings(_ pct: Double) -> String {
        if abs(pct) < 1.0 { return "same size" }
        if pct > 0 { return String(format: "-%.0f%% smaller", pct) }
        return String(format: "+%.0f%% larger", abs(pct))
    }
}
