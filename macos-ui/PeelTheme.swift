import AppKit
import Foundation

// MARK: - Semantic Catalog & Format Mapping (Peel v2.0)

enum PeelFamily: String {
    case image, video, audio, document, subtitle, archive, tool, action

    var accentColor: NSColor {
        // Single-accent discipline: Solar Tangerine across interactive highlights
        PeelTokens.accentSolid
    }

    var symbolName: String {
        switch self {
        case .image:    return "photo"
        case .video:    return "film"
        case .audio:    return "waveform"
        case .document: return "doc.text"
        case .subtitle: return "captions.bubble"
        case .archive:  return "archivebox"
        case .tool:     return "slider.horizontal.3"
        case .action:   return "bolt"
        }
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
    case muteVideo
    case extractArchive
    case subtitleTxt
    case stripMetadata
    case mergePDF
    case splitPDF
    case readQR
    case makeArchive(format: String)
    case airdrop
    case shelf
    case copyFiles
    case moveFiles
    case copyPath
    case openTerminal
}

enum WheelMode: String {
    case convert = "CONVERT"
    case tools = "TOOLS"
    case actions = "ACTIONS"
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
}

enum PeelTheme {
    static let successColor = PeelTokens.success
    static let errorColor = PeelTokens.error

    static func family(for format: String) -> PeelFamily {
        switch format.lowercased() {
        case "jpg", "jpeg", "png", "heic", "webp", "tiff", "bmp", "gif":                                 return .image
        case "mp4", "h265", "av1", "prores", "mov", "mkv", "avi", "wmv", "webm", "m4v", "flv", "ts", "3gp": return .video
        case "mp3", "m4a", "alac", "wav", "flac", "ogg", "opus", "aiff", "aac", "wma":                  return .audio
        case "pdf", "docx", "rtf", "txt", "html", "odt":                                                 return .document
        case "srt", "vtt":                                                                                return .subtitle
        case "zip", "tar", "tar.gz", "targz":                                                            return .archive
        default:                                                                                          return .tool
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

    static func canCompress(sourceFormats: [String]) -> Bool {
        let compressible: Set<String> = [
            "jpg", "jpeg", "png", "heic", "webp", "tiff", "pdf",
            "mp4", "h265", "av1", "mov", "mkv", "webm", "avi", "wmv", "m4v", "flv", "ts", "3gp",
            "mp3", "m4a", "ogg", "opus", "aac", "wma",
        ]
        return !sourceFormats.isEmpty && sourceFormats.allSatisfy { compressible.contains($0.lowercased()) }
    }

    /// Clean Convert wheel: pure typography format petals ONLY (no redundant icons, no cramped wedges).
    /// Compression & utilities live cleanly in `⌘ Tools` (and Shrink is surfaced via dock pill or Tools wheel).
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

        // Subtitle quick export includes plain TXT right alongside SRT/VTT
        let allSub = !sourceFormats.isEmpty && sourceFormats.allSatisfy { $0 == "srt" || $0 == "vtt" }
        var extraTail: [WheelItem] = []
        if allSub {
            extraTail.append(WheelItem(
                id: "tool:subtxt", label: "TXT", subtitle: "plain dialogue text",
                symbol: "doc.plaintext", family: .document, children: [], actionKind: .subtitleTxt
            ))
        }

        // PDF smart wheel (no misleading `▸` arrow on Shrink!)
        if !sourceFormats.isEmpty && sourceFormats.allSatisfy({ $0.lowercased() == "pdf" }) {
            var pdfItems: [WheelItem] = [
                WheelItem(id: "tool:shrinksheet", label: "SHRINK", subtitle: "choose % & quality",
                          symbol: "arrow.down.right.and.arrow.up.left", family: .tool, children: [], actionKind: .shrinkSheet),
                WheelItem(id: "tool:strip", label: "METADATA", subtitle: "strip metadata",
                          symbol: "info.circle", family: .tool, children: [], actionKind: .stripMetadata),
                WheelItem(id: "tool:zip", label: "ZIP", subtitle: "pack archive",
                          symbol: "archivebox", family: .archive, children: [], actionKind: .makeArchive(format: "zip")),
            ]
            if fileCount >= 2 {
                pdfItems.insert(WheelItem(id: "tool:mergepdf", label: "MERGE", subtitle: "combine PDFs",
                                          symbol: "doc.on.doc", family: .document, children: [], actionKind: .mergePDF), at: 1)
            } else {
                pdfItems.insert(WheelItem(id: "tool:splitpdf", label: "SPLIT", subtitle: "pages to PDFs",
                                          symbol: "scissors", family: .document, children: [], actionKind: .splitPDF), at: 1)
            }
            return pdfItems
        }

        if formats.count + extraTail.count <= 8 {
            return formats.map(makeItem) + extraTail
        }

        let ordered: [String]
        if !pinned.isEmpty {
            let favs = pinned.filter { formats.contains($0) }
            let rest = formats.filter { !favs.contains($0) }
            ordered = favs + rest
        } else {
            ordered = formats
        }

        let maxDirect = 5
        let topDirect = Array(ordered.prefix(maxDirect)).map(makeItem)
        let overflow = Array(ordered.dropFirst(maxDirect))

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
            groups.append(WheelItem(id: "group:video", label: "VIDEO", subtitle: "\(videoOverflow.count) formats",
                                    symbol: "film", family: .video, children: Array(videoOverflow.prefix(8)), actionKind: .group))
        }
        if !audioOverflow.isEmpty {
            groups.append(WheelItem(id: "group:audio", label: "AUDIO", subtitle: "\(audioOverflow.count) formats",
                                    symbol: "waveform", family: .audio, children: Array(audioOverflow.prefix(8)), actionKind: .group))
        }
        if !otherOverflow.isEmpty {
            groups.append(WheelItem(id: "group:other", label: "MORE", subtitle: "\(otherOverflow.count) formats",
                                    symbol: "ellipsis.circle", family: .tool, children: Array(otherOverflow.prefix(8)), actionKind: .group))
        }
        return topDirect + groups + extraTail
    }

    /// Unique minimalist SF Symbol per tool — zero duplicate icons!
    static func buildToolsItems(urls: [URL], sourceFormats: [String]) -> [WheelItem] {
        var items: [WheelItem] = []
        let allPDF = !sourceFormats.isEmpty && sourceFormats.allSatisfy { $0 == "pdf" }
        let allVideo = !sourceFormats.isEmpty && sourceFormats.allSatisfy { family(for: $0) == .video }
        let allArchive = !sourceFormats.isEmpty && sourceFormats.allSatisfy { family(for: $0) == .archive }
        let allSub = !sourceFormats.isEmpty && sourceFormats.allSatisfy { family(for: $0) == .subtitle }
        let hasImage = sourceFormats.contains { family(for: $0) == .image }

        if canCompress(sourceFormats: sourceFormats) {
            items.append(WheelItem(
                id: "tool:shrinksheet", label: "SHRINK", subtitle: "target % or MB",
                symbol: "arrow.down.right.and.arrow.up.left", family: .tool, children: [], actionKind: .shrinkSheet
            ))
        }
        if allVideo {
            items.append(WheelItem(
                id: "tool:mute", label: "MUTE", subtitle: "remove audio (lossless)",
                symbol: "speaker.slash", family: .video, children: [], actionKind: .muteVideo
            ))
        }
        if allArchive {
            items.append(WheelItem(
                id: "tool:extract", label: "EXTRACT", subtitle: "unzip safely",
                symbol: "shippingbox.and.arrow.backward", family: .archive, children: [], actionKind: .extractArchive
            ))
        }
        if allSub {
            items.append(WheelItem(
                id: "tool:subtxt", label: "TO TXT", subtitle: "strip timestamps",
                symbol: "doc.plaintext", family: .subtitle, children: [], actionKind: .subtitleTxt
            ))
        }
        if !sourceFormats.isEmpty && !allArchive && !allSub {
            items.append(WheelItem(
                id: "tool:strip", label: "CLEAN", subtitle: "strip metadata",
                symbol: "info.circle", family: .tool, children: [], actionKind: .stripMetadata
            ))
        }
        if allPDF && urls.count >= 2 {
            items.append(WheelItem(
                id: "tool:mergepdf", label: "MERGE", subtitle: "combine PDFs",
                symbol: "doc.on.doc", family: .document, children: [], actionKind: .mergePDF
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
                symbol: "qrcode.viewfinder", family: .tool, children: [], actionKind: .readQR
            ))
        }
        if !allArchive {
            items.append(WheelItem(
                id: "tool:zip", label: "ZIP", subtitle: "pack archive",
                symbol: "archivebox", family: .archive, children: [], actionKind: .makeArchive(format: "zip")
            ))
            items.append(WheelItem(
                id: "tool:targz", label: "TAR.GZ", subtitle: "gzip archive",
                symbol: "shippingbox", family: .archive, children: [], actionKind: .makeArchive(format: "targz")
            ))
        }
        return items
    }

    /// All 6 Tangerine-parity file actions with crisp distinct SF Symbols!
    static func buildActionItems() -> [WheelItem] {
        [
            WheelItem(id: "act:airdrop",  label: "AIRDROP",   subtitle: "share nearby",
                      symbol: "airplayaudio", family: .action, children: [], actionKind: .airdrop),
            WheelItem(id: "act:shelf",    label: "FLOAT",     subtitle: "pin to shelf",
                      symbol: "pin", family: .action, children: [], actionKind: .shelf),
            WheelItem(id: "act:copy",     label: "COPY",      subtitle: "copy files",
                      symbol: "doc.on.doc", family: .action, children: [], actionKind: .copyFiles),
            WheelItem(id: "act:move",     label: "MOVE",      subtitle: "choose folder",
                      symbol: "folder", family: .action, children: [], actionKind: .moveFiles),
            WheelItem(id: "act:copypath", label: "PATH",      subtitle: "copy posix",
                      symbol: "link", family: .action, children: [], actionKind: .copyPath),
            WheelItem(id: "act:terminal", label: "TERMINAL",  subtitle: "open shell",
                      symbol: "terminal", family: .action, children: [], actionKind: .openTerminal),
        ]
    }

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
        case .obsidianDark: return true
        case .lightFrosted: return false
        case .matchSystem:
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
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
