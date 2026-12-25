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

func matchesSwapWH(_ o: UInt32) -> Bool {
    o == 5 || o == 6 || o == 7 || o == 8
}

func applyOrientationTransform(ctx: CGContext, orientation: UInt32, outW: Int, outH: Int) {
    let w = CGFloat(outW)
    let h = CGFloat(outH)
    switch orientation {
    case 2: // flip horizontal
        ctx.translateBy(x: w, y: 0)
        ctx.scaleBy(x: -1, y: 1)
    case 3: // rotate 180
        ctx.translateBy(x: w, y: h)
        ctx.rotate(by: .pi)
    case 4: // flip vertical
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
    case 5: // transpose
        ctx.translateBy(x: w, y: 0)
        ctx.rotate(by: .pi / 2)
        ctx.scaleBy(x: 1, y: -1)
    case 6: // rotate 90 CW (iPhone portrait!)
        ctx.translateBy(x: 0, y: h)
        ctx.rotate(by: -.pi / 2)
    case 7: // transverse
        ctx.translateBy(x: 0, y: h)
        ctx.rotate(by: -.pi / 2)
        ctx.scaleBy(x: 1, y: -1)
    case 8: // rotate 90 CCW
        ctx.translateBy(x: w, y: 0)
        ctx.rotate(by: .pi / 2)
    default:
        break
    }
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

    // Decode directly via ImageIO (no GPU/Metal dependency; works headless & in sandboxes)
    guard let src = CGImageSourceCreateWithURL(inURL as CFURL, nil),
          let rawCG = CGImageSourceCreateImageAtIndex(src, 0, nil),
          rawCG.width > 0 && rawCG.height > 0
    else {
        throw HelperError.message("Unable to decode input image: \(inputPath)")
    }

    let propsMap = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
    let orientation = (propsMap?[kCGImagePropertyOrientation] as? UInt32) ?? 1

    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let swapsWH = matchesSwapWH(orientation)
    let outW = swapsWH ? rawCG.height : rawCG.width
    let outH = swapsWH ? rawCG.width : rawCG.height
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

    // Apply EXIF orientation bake so portrait photos are upright in every output format
    applyOrientationTransform(ctx: ctx, orientation: orientation, outW: outW, outH: outH)
    ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: rawCG.width, height: rawCG.height))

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

    let dpiScale: CGFloat = quality >= 0.8 ? 1.5 : (quality >= 0.6 ? 1.25 : 1.0)
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let consumer = CGDataConsumer(url: outURL as CFURL),
          let pdfCtx = CGContext(consumer: consumer, mediaBox: nil, nil)
    else {
        throw HelperError.message("Failed to create compressed PDF output context")
    }

    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i) else { continue }
        var pageBox = page.bounds(for: .mediaBox)
        let pxW = max(1, Int((pageBox.width * dpiScale).rounded()))
        let pxH = max(1, Int((pageBox.height * dpiScale).rounded()))

        guard let bmp = CGContext(
            data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
            space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw HelperError.message("Failed to allocate page raster buffer")
        }
        bmp.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        bmp.fill(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        bmp.scaleBy(x: dpiScale, y: dpiScale)
        page.draw(with: .mediaBox, to: bmp)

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
    print("{\"output\":\"\(outputPath)\",\"pages\":\(check.pageCount)}")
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

// Entrypoint
let cliArgs = Array(CommandLine.arguments.dropFirst())
guard let cmd = cliArgs.first else {
    fputs("peel-native: missing subcommand (convert-image | verify-pdf | merge-pdfs | split-pdf | read-qr)\n", stderr)
    exit(2)
}

do {
    switch cmd {
    case "convert-image": try convertImage(args: Array(cliArgs.dropFirst()))
    case "verify-pdf": try verifyPDF(args: Array(cliArgs.dropFirst()))
    case "compress-pdf": try compressPDF(args: Array(cliArgs.dropFirst()))
    case "merge-pdfs": try mergePDFs(args: Array(cliArgs.dropFirst()))
    case "split-pdf": try splitPDF(args: Array(cliArgs.dropFirst()))
    case "read-qr": try readQR(args: Array(cliArgs.dropFirst()))
    default:
        throw HelperError.message("unknown subcommand: \(cmd)")
    }
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
