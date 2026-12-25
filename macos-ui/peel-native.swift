import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

// Native macOS helper bundled inside Peel.app/Contents/MacOS/peel-native.
// Handles ImageIO + CoreGraphics alpha flattening / EXIF orientation / Display P3 -> sRGB,
// PDFKit structural verification / merge / split, and Vision QR/barcode reading.

enum HelperError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self {
        case .message(let m): return m
        }
    }
}

func argValue(_ flag: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

func multiArgValues(_ flag: String, in args: [String]) -> [String] {
    guard let idx = args.firstIndex(of: flag) else { return [] }
    var values: [String] = []
    for i in (idx + 1)..<args.count {
        if args[i].hasPrefix("--") { break }
        values.append(args[i])
    }
    return values
}

func utType(for format: String) -> UTType? {
    switch format.lowercased() {
    case "jpg", "jpeg": return .jpeg
    case "png": return .png
    case "heic", "heif": return .heic
    case "tif", "tiff": return .tiff
    case "bmp": return .bmp
    case "gif": return .gif
    default: return nil
    }
}

func convertImage(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outputPath = argValue("--output", in: args),
          let format = argValue("--format", in: args)
    else {
        throw HelperError.message("usage: convert-image --input <src> --output <dst> --format <ext> [--quality 0.88] [--flatten-white|--keep-alpha]")
    }

    let quality = Double(argValue("--quality", in: args) ?? "0.88") ?? 0.88
    let flattenWhite = args.contains("--flatten-white") || format.lowercased() == "jpg" || format.lowercased() == "jpeg"

    let inURL = URL(fileURLWithPath: inputPath)
    let outURL = URL(fileURLWithPath: outputPath)

    // Decode directly via ImageIO thumbnail transform (handles ALL 8 EXIF orientations natively, no manual matrix bugs!)
    guard let src = CGImageSourceCreateWithURL(inURL as CFURL, nil) else {
        throw HelperError.message("Unable to open input image: \(inputPath)")
    }
    let propsMap = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
    let rawW = (propsMap?[kCGImagePropertyPixelWidth] as? Int) ?? 0
    let rawH = (propsMap?[kCGImagePropertyPixelHeight] as? Int) ?? 0
    let maxDim = max(rawW, rawH)

    let orientedCG: CGImage
    if maxDim > 0 {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDim,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              img.width > 0 && img.height > 0
        else {
            throw HelperError.message("Unable to decode oriented image: \(inputPath)")
        }
        orientedCG = img
    } else {
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, nil), img.width > 0 && img.height > 0 else {
            throw HelperError.message("Unable to decode input image: \(inputPath)")
        }
        orientedCG = img
    }

    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let outW = orientedCG.width
    let outH = orientedCG.height
    let alphaInfo: CGImageAlphaInfo = flattenWhite ? .noneSkipLast : .premultipliedLast

    guard let ctx = CGContext(
        data: nil,
        width: outW,
        height: outH,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: srgb,
        bitmapInfo: alphaInfo.rawValue
    ) else {
        throw HelperError.message("Failed to allocate sRGB bitmap context")
    }

    if flattenWhite {
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
    }

    ctx.draw(orientedCG, in: CGRect(x: 0, y: 0, width: outW, height: outH))

    guard let finalCG = ctx.makeImage() else {
        throw HelperError.message("Failed to finalize sRGB CGImage")
    }

    if format.lowercased() == "pdf" {
        var mediaBox = CGRect(x: 0, y: 0, width: finalCG.width, height: finalCG.height)
        guard let pdfCtx = CGContext(outURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw HelperError.message("Failed to create PDF output context")
        }
        pdfCtx.beginPDFPage(nil)
        pdfCtx.draw(finalCG, in: mediaBox)
        pdfCtx.endPDFPage()
        pdfCtx.closePDF()

        guard let doc = PDFDocument(url: outURL), !doc.isLocked, doc.pageCount > 0 else {
            throw HelperError.message("Generated PDF failed PDFKit verification")
        }
        return
    }

    guard let type = utType(for: format) else {
        throw HelperError.message("Unsupported image output format: \(format)")
    }

    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, type.identifier as CFString, 1, nil) else {
        throw HelperError.message("Unable to create ImageIO destination for \(type.identifier)")
    }

    var props: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: quality
    ]
    if flattenWhite {
        props[kCGImageDestinationBackgroundColor] = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    }

    CGImageDestinationAddImage(dest, finalCG, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        throw HelperError.message("ImageIO failed to finalize output file")
    }

    // Strict post-write verification: re-open and confirm positive pixel dimensions
    guard let verifySrc = CGImageSourceCreateWithURL(outURL as CFURL, nil),
          let verifyImg = CGImageSourceCreateImageAtIndex(verifySrc, 0, nil),
          verifyImg.width > 0 && verifyImg.height > 0
    else {
        throw HelperError.message("Output image failed ImageIO re-decode verification")
    }
}

func verifyPDF(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args) else {
        throw HelperError.message("usage: verify-pdf --input <path>")
    }
    let url = URL(fileURLWithPath: inputPath)
    guard let doc = PDFDocument(url: url) else {
        throw HelperError.message("PDFKit could not parse PDF")
    }
    if doc.isLocked {
        throw HelperError.message("PDF is password-protected / locked")
    }
    if doc.pageCount < 1 {
        throw HelperError.message("PDF contains 0 pages")
    }
    print("{\"pages\":\(doc.pageCount),\"locked\":false}")
}

func compressPDF(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outputPath = argValue("--output", in: args)
    else {
        throw HelperError.message("usage: compress-pdf --input <src> --output <dst> [--quality 0.45]")
    }
    let quality = Double(argValue("--quality", in: args) ?? "0.45") ?? 0.45
    let srcURL = URL(fileURLWithPath: inputPath)
    let outURL = URL(fileURLWithPath: outputPath)
    guard let doc = PDFDocument(url: srcURL), !doc.isLocked, doc.pageCount > 0 else {
        throw HelperError.message("Unable to open unlocked PDF for compression: \(inputPath)")
    }

    let targetDPI: CGFloat = quality >= 0.8 ? 150.0 : (quality >= 0.6 ? 120.0 : (quality >= 0.4 ? 96.0 : 72.0))
    let maxSidePx: CGFloat = 2400.0
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let consumer = CGDataConsumer(url: outURL as CFURL),
          let pdfCtx = CGContext(consumer: consumer, mediaBox: nil, nil)
    else {
        throw HelperError.message("Failed to create compressed PDF output context")
    }

    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i) else { continue }
        let crop = page.bounds(for: .cropBox)
        let rot = page.rotation % 360
        let isRotated90 = (rot == 90 || rot == 270)
        let outPtW = isRotated90 ? crop.height : crop.width
        let outPtH = isRotated90 ? crop.width : crop.height
        let rawScale = targetDPI / 72.0
        let clampScale = min(rawScale, maxSidePx / max(1, max(outPtW, outPtH)))
        let pxW = max(1, Int((outPtW * clampScale).rounded()))
        let pxH = max(1, Int((outPtH * clampScale).rounded()))

        guard let bmp = CGContext(
            data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
            space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw HelperError.message("Failed to allocate page raster buffer")
        }
        bmp.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        bmp.fill(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        bmp.scaleBy(x: clampScale, y: clampScale)
        bmp.concatenate(page.transform(for: .cropBox))
        page.draw(with: .cropBox, to: bmp)

        guard let cgPage = bmp.makeImage() else { continue }
        let jpegData = NSMutableData()
        guard let imgDest = CGImageDestinationCreateWithData(jpegData, UTType.jpeg.identifier as CFString, 1, nil) else {
            continue
        }
        CGImageDestinationAddImage(imgDest, cgPage, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(imgDest),
              let jpProvider = CGDataProvider(data: jpegData),
              let jpegCG = CGImage(jpegDataProviderSource: jpProvider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { continue }

        var pageBox = CGRect(x: 0, y: 0, width: outPtW, height: outPtH)
        pdfCtx.beginPage(mediaBox: &pageBox)
        pdfCtx.draw(jpegCG, in: pageBox)
        pdfCtx.endPage()
    }
    pdfCtx.closePDF()

    guard let check = PDFDocument(url: outURL), !check.isLocked, check.pageCount == doc.pageCount else {
        throw HelperError.message("Compressed PDF failed PDFKit page-count verification")
    }
    print("{\"pages\":\(check.pageCount),\"quality\":\(quality)}")
}

func mergePDFs(args: [String]) throws {
    let inputs = multiArgValues("--inputs", in: args)
    guard !inputs.isEmpty, let outputPath = argValue("--output", in: args) else {
        throw HelperError.message("usage: merge-pdfs --inputs <p1> <p2>... --output <dst>")
    }
    let merged = PDFDocument()
    var expectedPages = 0
    for path in inputs {
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
            throw HelperError.message("Failed to open PDF: \(path)")
        }
        if doc.isLocked {
            throw HelperError.message("PDF is locked: \(path)")
        }
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i) {
                merged.insert(page, at: merged.pageCount)
                expectedPages += 1
            }
        }
    }
    let outURL = URL(fileURLWithPath: outputPath)
    guard merged.write(to: outURL),
          let check = PDFDocument(url: outURL),
          check.pageCount == expectedPages
    else {
        throw HelperError.message("Merged PDF failed verification")
    }
    let data = try JSONSerialization.data(withJSONObject: ["output": outputPath, "pages": check.pageCount])
    print(String(data: data, encoding: .utf8) ?? "{}")
}

func splitPDF(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outDirPath = argValue("--output-dir", in: args)
    else {
        throw HelperError.message("usage: split-pdf --input <src> --output-dir <dir>")
    }
    let srcURL = URL(fileURLWithPath: inputPath)
    guard let doc = PDFDocument(url: srcURL), !doc.isLocked, doc.pageCount > 0 else {
        throw HelperError.message("Unable to open unlocked PDF: \(inputPath)")
    }
    let outDir = URL(fileURLWithPath: outDirPath)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let stem = srcURL.deletingPathExtension().lastPathComponent
    var outputs: [String] = []

    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i) else { continue }
        let single = PDFDocument()
        single.insert(page, at: 0)
        let pageURL = outDir.appendingPathComponent(String(format: "%@-page-%02d.pdf", stem, i + 1))
        guard single.write(to: pageURL),
              let check = PDFDocument(url: pageURL),
              check.pageCount == 1
        else {
            throw HelperError.message("Split page \(i + 1) failed verification")
        }
        outputs.append(pageURL.path)
    }

    let data = try JSONSerialization.data(withJSONObject: ["outputs": outputs])
    print(String(data: data, encoding: .utf8) ?? "{}")
}

func readQR(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args) else {
        throw HelperError.message("usage: read-qr --input <image>")
    }
    let url = URL(fileURLWithPath: inputPath)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else {
        throw HelperError.message("Unable to open image for QR detection")
    }

    var results: [String] = []
    let request = VNDetectBarcodesRequest { req, _ in
        if let obs = req.results as? [VNBarcodeObservation] {
            for item in obs {
                if let payload = item.payloadStringValue, !payload.isEmpty {
                    results.append(payload)
                }
            }
        }
    }

    let handler = VNImageRequestHandler(cgImage: cgImg, options: [:])
    try handler.perform([request])

    let data = try JSONSerialization.data(withJSONObject: ["codes": results])
    print(String(data: data, encoding: .utf8) ?? "{\"codes\":[]}")
}

func removeBackground(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outputPath = argValue("--output", in: args)
    else {
        throw HelperError.message("usage: remove-bg --input <src> --output <dst.png>")
    }
    guard #available(macOS 14.0, *) else {
        throw HelperError.message("Background removal requires macOS 14 (Sonoma) or later")
    }

    let inURL = URL(fileURLWithPath: inputPath)
    let outURL = URL(fileURLWithPath: outputPath)
    guard let ciInput = CIImage(contentsOf: inURL, options: [.applyOrientationProperty: true]) else {
        throw HelperError.message("Unable to load image: \(inputPath)")
    }

    let req = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(ciImage: ciInput, options: [:])
    try handler.perform([req])

    guard let obs = req.results?.first, !obs.allInstances.isEmpty else {
        throw HelperError.message("No clear foreground subject detected")
    }

    let maskBuffer = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
    let maskCI = CIImage(cvPixelBuffer: maskBuffer)
    let clearBG = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: ciInput.extent)

    guard let blend = CIFilter(name: "CIBlendWithMask") else {
        throw HelperError.message("CoreImage blend filter unavailable")
    }
    blend.setValue(ciInput, forKey: kCIInputImageKey)
    blend.setValue(clearBG, forKey: kCIInputBackgroundImageKey)
    blend.setValue(maskCI, forKey: kCIInputMaskImageKey)

    guard let blended = blend.outputImage else {
        throw HelperError.message("Failed to composite transparent background")
    }
    let ctx = CIContext(options: [.useSoftwareRenderer: false])
    guard let cgOut = ctx.createCGImage(blended, from: ciInput.extent) ??
        CIContext(options: [.useSoftwareRenderer: true]).createCGImage(blended, from: ciInput.extent)
    else {
        throw HelperError.message("Failed to render transparent PNG")
    }
    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw HelperError.message("Failed to create PNG destination")
    }
    CGImageDestinationAddImage(dest, cgOut, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw HelperError.message("Failed to write PNG output")
    }
    let json = try JSONSerialization.data(withJSONObject: ["output": outURL.path, "width": cgOut.width, "height": cgOut.height])
    print(String(data: json, encoding: .utf8) ?? "{}")
}

func runOCR(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args) else {
        throw HelperError.message("usage: ocr --input <image-or-pdf>")
    }
    let url = URL(fileURLWithPath: inputPath)
    let ext = url.pathExtension.lowercased()

    func ocrImage(_ cg: CGImage) throws -> String {
        var lines: [String] = []
        let req = VNRecognizeTextRequest { r, _ in
            guard let obs = r.results as? [VNRecognizedTextObservation] else { return }
            for item in obs {
                if let top = item.topCandidates(1).first?.string {
                    lines.append(top)
                }
            }
        }
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try handler.perform([req])
        return lines.joined(separator: "\n")
    }

    var text = ""
    if ext == "pdf", let doc = PDFDocument(url: url), !doc.isLocked {
        var pages: [String] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let embedded = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !embedded.isEmpty {
                pages.append(embedded)
            } else {
                let bounds = page.bounds(for: .cropBox)
                let scale: CGFloat = 2.0
                let w = max(1, Int(bounds.width * scale))
                let h = max(1, Int(bounds.height * scale))
                let cs = CGColorSpace(name: CGColorSpace.sRGB)!
                if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
                    page.draw(with: .cropBox, to: ctx)
                    if let cg = ctx.makeImage() {
                        pages.append(try ocrImage(cg))
                    }
                }
            }
        }
        text = pages.joined(separator: "\n\n")
    } else {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else {
            throw HelperError.message("Unable to open file for OCR: \(inputPath)")
        }
        text = try ocrImage(cg)
    }

    let data = try JSONSerialization.data(withJSONObject: ["text": text])
    print(String(data: data, encoding: .utf8) ?? "{\"text\":\"\"}")
}

func watermarkPDF(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outputPath = argValue("--output", in: args),
          let text = argValue("--text", in: args),
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
        throw HelperError.message("usage: watermark-pdf --input <src.pdf> --output <dst.pdf> --text \"FOR KYC ONLY\"")
    }
    let inURL = URL(fileURLWithPath: inputPath)
    let outURL = URL(fileURLWithPath: outputPath)
    guard let doc = PDFDocument(url: inURL), !doc.isLocked, doc.pageCount > 0 else {
        throw HelperError.message("Unable to open unlocked PDF: \(inputPath)")
    }

    guard let pdfCtx = CGContext(outURL as CFURL, mediaBox: nil, nil) else {
        throw HelperError.message("Failed to create output PDF context")
    }

    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i) else { continue }
        var box = page.bounds(for: .cropBox)
        pdfCtx.beginPage(mediaBox: &box)
        page.draw(with: .cropBox, to: pdfCtx)

        // Diagonal translucent stamp preserving original crisp vector text underneath!
        pdfCtx.saveGState()
        pdfCtx.translateBy(x: box.midX, y: box.midY)
        pdfCtx.rotate(by: -0.58) // ~-33 degrees
        let fontSize = max(24, min(box.width, box.height) * 0.068)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: fontSize),
            .foregroundColor: NSColor(srgbRed: 0.90, green: 0.16, blue: 0.12, alpha: 0.30),
        ]
        let ns = NSAttributedString(string: text, attributes: attrs)
        let sz = ns.size()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pdfCtx, flipped: false)
        ns.draw(at: NSPoint(x: -sz.width / 2, y: -sz.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        pdfCtx.restoreGState()

        pdfCtx.endPage()
    }
    pdfCtx.closePDF()

    guard let check = PDFDocument(url: outURL), check.pageCount == doc.pageCount else {
        throw HelperError.message("Watermarked PDF failed page-count verification")
    }
    let json = try JSONSerialization.data(withJSONObject: ["output": outURL.path, "pages": check.pageCount])
    print(String(data: json, encoding: .utf8) ?? "{}")
}

func lockPDF(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outputPath = argValue("--output", in: args),
          let password = argValue("--password", in: args),
          !password.isEmpty
    else {
        throw HelperError.message("usage: lock-pdf --input <src.pdf> --output <dst.pdf> --password <pass>")
    }
    guard let doc = PDFDocument(url: URL(fileURLWithPath: inputPath)), !doc.isLocked else {
        throw HelperError.message("Unable to open unlocked PDF")
    }
    let outURL = URL(fileURLWithPath: outputPath)
    let ok = doc.write(to: outURL, withOptions: [
        PDFDocumentWriteOption.userPasswordOption: password,
        PDFDocumentWriteOption.ownerPasswordOption: password,
    ])
    guard ok, let check = PDFDocument(url: outURL), check.isLocked else {
        throw HelperError.message("Failed to write password-protected PDF")
    }
    print("{\"output\":\"locked\",\"locked\":true}")
}

func unlockPDF(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outputPath = argValue("--output", in: args),
          let password = argValue("--password", in: args)
    else {
        throw HelperError.message("usage: unlock-pdf --input <src.pdf> --output <dst.pdf> --password <pass>")
    }
    guard let doc = PDFDocument(url: URL(fileURLWithPath: inputPath)) else {
        throw HelperError.message("Unable to open PDF")
    }
    if doc.isLocked && !doc.unlock(withPassword: password) {
        throw HelperError.message("Incorrect PDF password")
    }
    // Copy unlocked pages into a fresh PDFDocument so PDFKit drops original encryption metadata!
    let cleanDoc = PDFDocument()
    for i in 0..<doc.pageCount {
        if let page = doc.page(at: i) {
            cleanDoc.insert(page, at: cleanDoc.pageCount)
        }
    }
    let outURL = URL(fileURLWithPath: outputPath)
    guard cleanDoc.write(to: outURL), let check = PDFDocument(url: outURL), !check.isLocked, check.pageCount == doc.pageCount else {
        throw HelperError.message("Failed to save unlocked PDF")
    }
    let json = try JSONSerialization.data(withJSONObject: ["output": outURL.path, "pages": check.pageCount])
    print(String(data: json, encoding: .utf8) ?? "{}")
}

func pdfToImages(args: [String]) throws {
    guard let inputPath = argValue("--input", in: args),
          let outDirPath = argValue("--output-dir", in: args)
    else {
        throw HelperError.message("usage: pdf-to-images --input <src.pdf> --output-dir <dir> [--format png|jpg]")
    }
    let fmt = (argValue("--format", in: args) ?? "png").lowercased()
    let isJPG = (fmt == "jpg" || fmt == "jpeg")
    let outType = isJPG ? UTType.jpeg : UTType.png
    let ext = isJPG ? "jpg" : "png"

    let srcURL = URL(fileURLWithPath: inputPath)
    guard let doc = PDFDocument(url: srcURL), !doc.isLocked, doc.pageCount > 0 else {
        throw HelperError.message("Unable to open unlocked PDF")
    }
    let outDir = URL(fileURLWithPath: outDirPath)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let stem = srcURL.deletingPathExtension().lastPathComponent
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var outputs: [String] = []

    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i) else { continue }
        let bounds = page.bounds(for: .cropBox)
        let scale: CGFloat = 2.0
        let w = max(1, Int(bounds.width * scale))
        let h = max(1, Int(bounds.height * scale))
        let alpha: CGImageAlphaInfo = isJPG ? .noneSkipLast : .premultipliedLast
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: alpha.rawValue) else {
            throw HelperError.message("Failed to allocate image context")
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .cropBox, to: ctx)
        guard let cg = ctx.makeImage() else { continue }
        let fileURL = outDir.appendingPathComponent(String(format: "%@-page-%02d.%@", stem, i + 1, ext))
        guard let dest = CGImageDestinationCreateWithURL(fileURL as CFURL, outType.identifier as CFString, 1, nil) else { continue }
        CGImageDestinationAddImage(dest, cg, isJPG ? [kCGImageDestinationLossyCompressionQuality: 0.90] as CFDictionary : nil)
        if CGImageDestinationFinalize(dest) { outputs.append(fileURL.path) }
    }
    let json = try JSONSerialization.data(withJSONObject: ["outputs": outputs])
    print(String(data: json, encoding: .utf8) ?? "{}")
}

// Entrypoint
let cliArgs = Array(CommandLine.arguments.dropFirst())
guard let cmd = cliArgs.first else {
    fputs("peel-native: missing subcommand\n", stderr)
    exit(2)
}

do {
    switch cmd {
    case "convert-image": try convertImage(args: Array(cliArgs.dropFirst()))
    case "verify-pdf": try verifyPDF(args: Array(cliArgs.dropFirst()))
    case "compress-pdf": try compressPDF(args: Array(cliArgs.dropFirst()))
    case "merge-pdfs": try mergePDFs(args: Array(cliArgs.dropFirst()))
    case "split-pdf": try splitPDF(args: Array(cliArgs.dropFirst()))
    case "watermark-pdf": try watermarkPDF(args: Array(cliArgs.dropFirst()))
    case "lock-pdf": try lockPDF(args: Array(cliArgs.dropFirst()))
    case "unlock-pdf": try unlockPDF(args: Array(cliArgs.dropFirst()))
    case "pdf-to-images": try pdfToImages(args: Array(cliArgs.dropFirst()))
    case "read-qr": try readQR(args: Array(cliArgs.dropFirst()))
    case "remove-bg": try removeBackground(args: Array(cliArgs.dropFirst()))
    case "ocr": try runOCR(args: Array(cliArgs.dropFirst()))
    default:
        throw HelperError.message("unknown subcommand: \(cmd)")
    }
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
