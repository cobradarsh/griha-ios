import UIKit
import Vision
import CoreImage
import ImageIO

enum ImageTools {
    /// Upright copy at scale 1 with the longest side at most `maxSide` pixels.
    static func normalized(_ img: UIImage, maxSide: CGFloat = 3000) -> UIImage {
        let pxW = img.size.width * img.scale, pxH = img.size.height * img.scale
        guard pxW > 0, pxH > 0 else { return img }
        let k = min(1, maxSide / max(pxW, pxH))
        let target = CGSize(width: max(1, (pxW * k).rounded()), height: max(1, (pxH * k).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Turned a quarter turn clockwise.
    static func rotated(_ img: UIImage) -> UIImage {
        let w = img.size.width * img.scale, h = img.size.height * img.scale
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: h, height: w), format: fmt).image { ctx in
            let c = ctx.cgContext
            c.translateBy(x: h, y: 0)
            c.rotate(by: .pi / 2)
            img.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    static func thumbnail(url: URL, maxPixel: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Four corners of a page in image pixels (top-left origin).
struct Quad: Equatable {
    var tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint

    subscript(i: Int) -> CGPoint {
        get { [tl, tr, br, bl][i] }
        set {
            switch i {
            case 0: tl = newValue
            case 1: tr = newValue
            case 2: br = newValue
            default: bl = newValue
            }
        }
    }

    var points: [CGPoint] { [tl, tr, br, bl] }

    static func full(_ size: CGSize, inset: CGFloat = 0) -> Quad {
        let dx = size.width * inset, dy = size.height * inset
        return Quad(tl: CGPoint(x: dx, y: dy), tr: CGPoint(x: size.width - dx, y: dy),
                    br: CGPoint(x: size.width - dx, y: size.height - dy), bl: CGPoint(x: dx, y: size.height - dy))
    }

    /// Largest distance between matching corners, as a share of the image diagonal.
    func error(to other: Quad, in size: CGSize) -> Double {
        let diag = Double(hypot(size.width, size.height))
        return zip(points, other.points).map { Double(hypot($0.x - $1.x, $0.y - $1.y)) / diag }.max() ?? 1
    }
}

enum ScanFilter: String, CaseIterable, Identifiable {
    case clean, original, mono
    var id: String { rawValue }
    var title: String {
        switch self {
        case .clean: return "Clean"
        case .original: return "Original"
        case .mono: return "B&W"
        }
    }
}

/// Finds a bill's edges in a photo and flattens it.
enum EdgeDetector {
    static let context = CIContext()

    struct Found {
        var quad: Quad
        var method: String
        var confidence: Float
    }

    static func detect(_ image: UIImage) -> Found? {
        guard let cg = image.cgImage else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])

        // 1. Apple's document segmentation (the same model the document camera uses).
        let doc = VNDetectDocumentSegmentationRequest()
        if (try? handler.perform([doc])) != nil, let o = doc.results?.first, o.confidence >= 0.4, area(o) > 0.06 {
            return Found(quad: quad(o, w, h), method: "document", confidence: o.confidence)
        }
        // 2. Plain rectangle detection.
        let rect = VNDetectRectanglesRequest()
        rect.minimumConfidence = 0.5
        rect.maximumObservations = 6
        rect.minimumAspectRatio = 0.2
        rect.maximumAspectRatio = 1.0
        rect.quadratureTolerance = 35
        rect.minimumSize = 0.2
        if (try? handler.perform([rect])) != nil, let best = rect.results?.max(by: { area($0) < area($1) }) {
            return Found(quad: quad(best, w, h), method: "rectangle", confidence: best.confidence)
        }
        return nil
    }

    private static func quad(_ o: VNRectangleObservation, _ w: CGFloat, _ h: CGFloat) -> Quad {
        func p(_ n: CGPoint) -> CGPoint { CGPoint(x: n.x * w, y: (1 - n.y) * h) }
        return Quad(tl: p(o.topLeft), tr: p(o.topRight), br: p(o.bottomRight), bl: p(o.bottomLeft))
    }

    private static func area(_ o: VNRectangleObservation) -> CGFloat {
        let pts = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft]
        var s: CGFloat = 0
        for i in 0..<4 {
            let a = pts[i], b = pts[(i + 1) % 4]
            s += a.x * b.y - b.x * a.y
        }
        return abs(s) / 2
    }

    /// Perspective-corrects the quad to a flat page and applies the look.
    static func crop(_ image: UIImage, quad q: Quad, filter: ScanFilter) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let h = CGFloat(cg.height)
        func v(_ p: CGPoint) -> CIVector { CIVector(x: p.x, y: h - p.y) }
        var out = CIImage(cgImage: cg).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": v(q.tl), "inputTopRight": v(q.tr),
            "inputBottomRight": v(q.br), "inputBottomLeft": v(q.bl),
        ])
        out = look(filter, out)
        let extent = out.extent.integral
        guard extent.width > 4, extent.height > 4, let res = context.createCGImage(out, from: extent) else { return image }
        return ImageTools.normalized(UIImage(cgImage: res), maxSide: 2600)
    }

    static func look(_ f: ScanFilter, _ img: CIImage) -> CIImage {
        switch f {
        case .original:
            return img
        case .clean:
            return img
                .applyingFilter("CIHighlightShadowAdjust", parameters: ["inputShadowAmount": 0.55, "inputHighlightAmount": 1.0])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.12, kCIInputSaturationKey: 1.05,
                                                                kCIInputBrightnessKey: 0.03])
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 1.6, kCIInputIntensityKey: 0.5])
        case .mono:
            return img
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.45,
                                                                kCIInputBrightnessKey: 0.06])
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 1.6, kCIInputIntensityKey: 0.6])
        }
    }
}

/// On-device text recognition, joined back into printed rows for BillReader.
enum TextReader {
    static func rows(_ image: UIImage) -> [String] {
        guard let cg = image.cgImage else { return [] }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        req.recognitionLanguages = ["en-US"]
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
        guard (try? handler.perform([req])) != nil, let obs = req.results else { return [] }
        let boxes = obs.compactMap { o -> TextBox? in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return TextBox(text: t, x: Double(b.minX), y: Double(1 - b.maxY), w: Double(b.width), h: Double(b.height))
        }
        return TextRows.join(boxes)
    }

    /// Reads up to three pages, stopping once an amount is found.
    static func read(_ pages: [UIImage], meters: [String: String]) -> (BillGuess, [String]) {
        var lines: [String] = []
        var guess = BillGuess()
        for p in pages.prefix(3) {
            lines += rows(p)
            guess = BillReader.read(lines, meters: meters)
            if guess.amount != nil { break }
        }
        return (guess, lines)
    }
}
