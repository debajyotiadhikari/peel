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
    case trimMedia
    case speedVideo
    case snapshotVideo
    case normalizeAudio
    case visualizeAudio
    case stampPDF
    case lockPDF
    case pdfToImages
    case extractArchive
    case subtitleTxt
    case stripMetadata
    case mergePDF
    case splitPDF
    case readQR
    case removeBG
    case ocrText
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

        // PDF smart wheel (strictly 7 calm petals!)
        if !sourceFormats.isEmpty && sourceFormats.allSatisfy({ $0.lowercased() == "pdf" }) {
            var pdfItems: [WheelItem] = [
                WheelItem(id: "tool:shrinksheet", label: "SHRINK", subtitle: "size or % target",
                          symbol: "arrow.down.right.and.arrow.up.left", family: .tool, children: [], actionKind: .shrinkSheet),
                WheelItem(id: "tool:ocr", label: "OCR TEXT", subtitle: "copy all text",
                          symbol: "doc.text.viewfinder", family: .tool, children: [], actionKind: .ocrText),
                WheelItem(id: "tool:stamp", label: "STAMP", subtitle: "KYC / watermark",
                          symbol: "seal", family: .document, children: [], actionKind: .stampPDF),
                WheelItem(id: "tool:lock", label: "LOCK", subtitle: "add password",
                          symbol: "lock", family: .document, children: [], actionKind: .lockPDF),
                WheelItem(id: "tool:pdfpng", label: "TO PNG", subtitle: "pages as images",
                          symbol: "photo.on.rectangle", family: .image, children: [], actionKind: .pdfToImages),
                WheelItem(id: "tool:strip", label: "CLEAN", subtitle: "strip metadata",
                          symbol: "sparkles", family: .tool, children: [], actionKind: .stripMetadata),
            ]
            if fileCount >= 2 {
                pdfItems.insert(WheelItem(id: "tool:mergepdf", label: "MERGE", subtitle: "combine PDFs",
                                          symbol: "doc.on.doc", family: .document, children: [], actionKind: .mergePDF), at: 1)
            } else {
                pdfItems.insert(WheelItem(id: "tool:splitpdf", label: "SPLIT", subtitle: "pages to PDFs",
                                          symbol: "scissors", family: .document, children: [], actionKind: .splitPDF), at: 1)
            }
            return Array(pdfItems.prefix(7))
        }

        // 1-Click "Make Universal" hero petal for everyday users!
        var head: [WheelItem] = []
        if let first = sourceFormats.first?.lowercased(), sourceFormats.count >= 1 {
            let fam = family(for: first)
            let univ: (String, String)? = {
                switch fam {
                case .image: return first != "jpg" ? ("jpg", "universal photo") : nil
                case .video: return first != "mp4" ? ("mp4", "plays everywhere") : nil
                case .audio: return first != "mp3" ? ("mp3", "universal audio") : nil
                case .document: return first != "pdf" ? ("pdf", "universal doc") : nil
                default: return nil
                }
            }()
            if let (uFmt, uSub) = univ, formats.contains(uFmt) {
                head.append(WheelItem(
                    id: "fmt:\(uFmt)", label: uFmt.uppercased(), subtitle: uSub,
                    symbol: fam.symbolName, family: fam, children: [], actionKind: .convert(format: uFmt)
                ))
            }
        }
        let filteredFormats = formats.filter { f in !head.contains(where: { $0.id == "fmt:\(f)" }) }

        if head.count + filteredFormats.count + extraTail.count <= 7 {
            return head + filteredFormats.map(makeItem) + extraTail
        }

        let ordered: [String]
        if !pinned.isEmpty {
            let favs = pinned.filter { filteredFormats.contains($0) }
            let rest = filteredFormats.filter { !favs.contains($0) }
            ordered = favs + rest
        } else {
            ordered = filteredFormats
        }

        let maxDirect = max(3, 4 - head.count + 1)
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
        return head + topDirect + groups + extraTail
    }

    /// Unique minimalist SF Symbol per tool — zero duplicate icons!
    static func buildToolsItems(urls: [URL], sourceFormats: [String]) -> [WheelItem] {
        var items: [WheelItem] = []
        let allPDF = !sourceFormats.isEmpty && sourceFormats.allSatisfy { $0 == "pdf" }
        let allVideo = !sourceFormats.isEmpty && sourceFormats.allSatisfy { family(for: $0) == .video }
        let allAudio = !sourceFormats.isEmpty && sourceFormats.allSatisfy { family(for: $0) == .audio }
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
                id: "tool:trim", label: "TRIM", subtitle: "cut start → end",
                symbol: "scissors", family: .video, children: [], actionKind: .trimMedia
            ))
            items.append(WheelItem(
                id: "tool:speed", label: "SPEED", subtitle: "0.5× to 2×",
                symbol: "gauge.with.needle", family: .video, children: [], actionKind: .speedVideo
            ))
            items.append(WheelItem(
                id: "tool:mute", label: "MUTE", subtitle: "remove audio (lossless)",
                symbol: "speaker.slash", family: .video, children: [], actionKind: .muteVideo
            ))
            items.append(WheelItem(
                id: "tool:snap", label: "SNAP", subtitle: "save PNG frame",
                symbol: "camera", family: .image, children: [], actionKind: .snapshotVideo
            ))
        }
        if allAudio {
            items.append(WheelItem(
                id: "tool:norm", label: "NORM", subtitle: "-16 LUFS boost",
                symbol: "waveform.badge.plus", family: .audio, children: [], actionKind: .normalizeAudio
            ))
            items.append(WheelItem(
                id: "tool:trim", label: "TRIM", subtitle: "cut start → end",
                symbol: "scissors", family: .audio, children: [], actionKind: .trimMedia
            ))
            items.append(WheelItem(
                id: "tool:visual", label: "VISUAL", subtitle: "waveform MP4",
                symbol: "waveform.path.ecg", family: .audio, children: [], actionKind: .visualizeAudio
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
            if #available(macOS 14.0, *) {
                items.append(WheelItem(
                    id: "tool:removebg", label: "NO BG", subtitle: "cutout PNG",
                    symbol: "person.crop.rectangle", family: .image, children: [], actionKind: .removeBG
                ))
            }
            items.append(WheelItem(
                id: "tool:ocr", label: "OCR TEXT", subtitle: "copy text",
                symbol: "doc.text.viewfinder", family: .tool, children: [], actionKind: .ocrText
            ))
            items.append(WheelItem(
                id: "tool:qr", label: "SCAN QR", subtitle: "read & copy",
                symbol: "qrcode.viewfinder", family: .tool, children: [], actionKind: .readQR
            ))
        } else if allPDF && urls.count == 1 {
            items.append(WheelItem(
                id: "tool:ocr", label: "OCR TEXT", subtitle: "copy text",
                symbol: "doc.text.viewfinder", family: .tool, children: [], actionKind: .ocrText
            ))
        }
        if !allArchive {
            items.append(WheelItem(
                id: "tool:zip", label: "ZIP", subtitle: "windows-clean",
                symbol: "archivebox", family: .archive, children: [], actionKind: .makeArchive(format: "zip")
            ))
        }
        return Array(items.prefix(7))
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
        // Matches AC-3: 5 minimalist hollow glass petals with 1 top-right petal lifted outward ("peeling")
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            NSColor.black.setFill()
            let count = 5
            let step = (CGFloat.pi * 2.0) / CGFloat(count)
            let startOffset = CGFloat.pi / 2.0 + step / 2.0
            for i in 0..<count {
                let s = startOffset - CGFloat(i) * step - 0.14
                let e = s - step + 0.28
                let lift: CGFloat = (i == 1) ? 1.45 : 0.0
                let mid = (s + e) / 2.0
                let c = NSPoint(x: center.x + cos(mid) * lift, y: center.y + sin(mid) * lift)
                let p = PeelGeometry.roundedPetalPath(
                    center: c, innerR: 2.8, outerR: 6.9,
                    startRad: s, endRad: e,
                    gapPoints: 0.9, outerCorner: 1.4, innerCorner: 0.9
                )
                NSGraphicsContext.current?.cgContext.addPath(p)
                NSGraphicsContext.current?.cgContext.fillPath()
            }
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
