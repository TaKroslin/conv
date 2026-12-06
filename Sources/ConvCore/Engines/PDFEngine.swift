import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// 原生 PDF 处理：渲染成图、抽文字、合并、文字型文档合成 PDF。
public enum PDFEngine {

    /// PDF → 图片（逐页输出，返回生成的文件）
    public static func renderPages(
        _ source: URL,
        to target: Format,
        options: ConversionOptions,
        directory: URL,
        existing: inout Set<String>
    ) throws -> [URL] {
        guard let type = target.utType, ImageIOEngine.isLossy(target) || target == .png || target == .tiff else {
            throw ConversionError.unsupported("PDF 转 \(target.displayName) 不支持")
        }
        guard let document = CGPDFDocument(source as CFURL) else {
            throw ConversionError.engine("打不开 PDF：\(source.lastPathComponent)")
        }
        let stem = source.deletingPathExtension().lastPathComponent
        let dpi = max(36, min(600, options.pdfDPI))
        let scale = CGFloat(dpi) / 72.0

        var outputs: [URL] = []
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
            ) else {
                throw ConversionError.engine("创建位图失败（第 \(index) 页）")
            }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.scaleBy(x: scale, y: scale)
            ctx.drawPDFPage(page)

            guard let image = ctx.makeImage() else {
                throw ConversionError.engine("渲染失败（第 \(index) 页）")
            }
            let pageStem = document.numberOfPages > 1 ? "\(stem)-\(index)" : stem
            let destination = OutputNaming.uniqueDestination(
                stem: pageStem, target: target, directory: directory, existing: &existing
            )
            var properties: [CFString: Any] = [:]
            if ImageIOEngine.isLossy(target) {
                properties[kCGImageDestinationLossyCompressionQuality] = options.imageQuality
            }
            try ImageIOEngine.write(
                image: image, type: type, properties: properties, destination: destination
            )
            outputs.append(destination)
        }
        return outputs
    }

    /// PDF → 纯文本（有文字层才有内容）
    public static func extractText(_ source: URL, destination: URL) throws {
        guard let document = PDFDocument(url: source) else {
            throw ConversionError.engine("打不开 PDF：\(source.lastPathComponent)")
        }
        let text = document.string ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ConversionError.unsupported("这个 PDF 没有文字层，试试转成 TXT（OCR）")
        }
        try text.write(to: destination, atomically: true, encoding: .utf8)
    }

    public static func pageCount(_ source: URL) -> Int {
        PDFDocument(url: source)?.pageCount ?? 0
    }

    /// 多个 PDF 合并成一个
    public static func merge(_ sources: [URL], destination: URL) throws {
        let output = PDFDocument()
        var index = 0
        for source in sources {
            try Task.checkCancellation()
            guard let document = PDFDocument(url: source) else {
                throw ConversionError.engine("打不开 PDF：\(source.lastPathComponent)")
            }
            for pageIndex in 0..<document.pageCount {
                guard let page = document.page(at: pageIndex) else { continue }
                output.insert(page, at: index)
                index += 1
            }
        }
        guard index > 0 else { throw ConversionError.engine("合并后是空文档") }
        guard output.write(to: destination) else {
            throw ConversionError.engine("写入失败：\(destination.lastPathComponent)")
        }
    }

    // MARK: - 文字类文档 → PDF（CoreText 分页）

    public static func renderAttributedToPDF(_ attributed: NSAttributedString, destination: URL) throws {
        let pageSize = CGSize(width: 595, height: 842) // A4
        let margin = CGSize(width: 56, height: 64)
        let textRect = CGRect(
            x: margin.width,
            y: margin.height,
            width: pageSize.width - margin.width * 2,
            height: pageSize.height - margin.height * 2
        )

        guard let consumer = CGDataConsumer(url: destination as CFURL) else {
            throw ConversionError.engine("无法创建 PDF")
        }
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ConversionError.engine("无法创建 PDF 上下文")
        }

        let framesetter = CTFramesetterCreateWithAttributedString(attributed as CFAttributedString)
        var location = 0
        let total = attributed.length

        repeat {
            try Task.checkCancellation()
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            // 翻到 CoreText 的坐标系
            ctx.translateBy(x: 0, y: pageSize.height)
            ctx.scaleBy(x: 1, y: -1)

            let path = CGPath(rect: textRect, transform: nil)
            let frame = CTFramesetterCreateFrame(
                framesetter, CFRange(location: location, length: 0), path, nil
            )
            CTFrameDraw(frame, ctx)

            let visible = CTFrameGetVisibleStringRange(frame)
            ctx.restoreGState()
            ctx.endPDFPage()

            if visible.length <= 0 { break }
            location = visible.location + visible.length
        } while location < total

        ctx.closePDF()
    }
}
