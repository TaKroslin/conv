import Foundation
import CoreGraphics
import ImageIO
import Vision

/// 原生 OCR：Vision 的 VNRecognizeTextRequest（rev3，支持中文）。
public enum OCRVisionEngine {

    public static func convert(_ source: URL, options: ConversionOptions, destination: URL) throws {
        let format = Format.from(url: source)
        let text: String
        if format == .pdf {
            text = try recognizePDF(source, options: options)
        } else {
            text = try recognizeImage(source, options: options)
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConversionError.engine("没识别出文字（图片太糊或没有文字）")
        }
        try text.write(to: destination, atomically: true, encoding: .utf8)
    }

    // MARK: 图片

    public static func recognizeImage(_ source: URL, options: ConversionOptions) throws -> String {
        guard let src = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw ConversionError.engine("读不出图片：\(source.lastPathComponent)")
        }
        return try recognize(image: image, options: options)
    }

    static func recognize(image: CGImage, options: ConversionOptions) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.revision = VNRecognizeTextRequestRevision3
        let available = (try? request.supportedRecognitionLanguages()) ?? []
        let wanted = options.ocrLanguages.filter { language in
            available.isEmpty || available.contains(where: { $0.caseInsensitiveCompare(language) == .orderedSame })
        }
        request.recognitionLanguages = wanted.isEmpty ? options.ocrLanguages : wanted

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else { return "" }
        // Vision 的 y 轴从下往上，按视觉阅读顺序重排
        let sorted = observations.sorted { lhs, rhs in
            let dy = lhs.boundingBox.midY - rhs.boundingBox.midY
            if abs(dy) > 0.012 { return dy > 0 }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }
        return sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    // MARK: PDF

    public static func recognizePDF(_ source: URL, options: ConversionOptions) throws -> String {
        guard let document = CGPDFDocument(source as CFURL) else {
            throw ConversionError.engine("打不开 PDF：\(source.lastPathComponent)")
        }
        var pages: [String] = []
        let dpi: CGFloat = 200
        let scale = dpi / 72.0

        for index in 1...max(1, document.numberOfPages) {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let box = page.getBoxRect(.mediaBox)
            let width = max(1, Int(box.width * scale))
            let height = max(1, Int(box.height * scale))
            guard let ctx = CGContext(
                data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            ) else { continue }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.scaleBy(x: scale, y: scale)
            ctx.drawPDFPage(page)
            guard let image = ctx.makeImage() else { continue }
            let pageText = try recognize(image: image, options: options)
            if !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pages.append(document.numberOfPages > 1 ? "── 第 \(index) 页 ──\n\(pageText)" : pageText)
            }
        }
        return pages.joined(separator: "\n\n")
    }
}
