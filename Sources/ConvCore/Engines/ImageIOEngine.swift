import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// 原生图像转换：ImageIO 读写（HEIC/JPEG/PNG/TIFF/BMP/GIF/AVIF/JP2/PDF）。
/// 读得到的永远比写得多（webp/jxl 只读），写不了的由 CLI 引擎兜底。
public enum ImageIOEngine {

    public static func isLossy(_ format: Format) -> Bool {
        switch format {
        case .jpeg, .heic, .avif, .jp2, .webp, .jxl: return true
        default: return false
        }
    }

    /// 单图 → 单图
    public static func convert(
        _ source: URL,
        to target: Format,
        options: ConversionOptions,
        destination: URL
    ) throws {
        guard let type = target.utType else {
            throw ConversionError.unsupported("不支持的输出格式：\(target.displayName)")
        }
        guard let sourceRef = CGImageSourceCreateWithURL(source as CFURL, nil) else {
            throw ConversionError.engine("读不出这个图片：\(source.lastPathComponent)")
        }

        var properties: [CFString: Any] = [:]
        if isLossy(target) {
            properties[kCGImageDestinationLossyCompressionQuality] = max(0.05, min(1.0, options.imageQuality))
        }

        // 需要缩放时先缩，避免整图进内存两次
        if let maxEdge = options.maxEdge, needsResize(sourceRef, maxEdge: maxEdge) {
            guard let image = CGImageSourceCreateThumbnailAtIndex(sourceRef, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary) else {
                throw ConversionError.engine("缩放失败：\(source.lastPathComponent)")
            }
            try write(image: image, type: type, properties: properties, destination: destination)
            return
        }

        guard let dest = CGImageDestinationCreateWithURL(
            destination as CFURL, type.identifier as CFString, 1, nil
        ) else {
            throw ConversionError.engine("无法创建输出：\(destination.lastPathComponent)")
        }
        CGImageDestinationAddImageFromSource(dest, sourceRef, 0, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ConversionError.engine("写出失败：\(destination.lastPathComponent)")
        }
    }

    /// 多图 → 一个 PDF（每图一页，A4 内等比居中）
    public static func imagesToPDF(_ sources: [URL], destination: URL) throws {
        let pageSize = CGSize(width: 595, height: 842) // A4 @72dpi
        guard let consumer = CGDataConsumer(url: destination as CFURL) else {
            throw ConversionError.engine("无法创建 PDF")
        }
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ConversionError.engine("无法创建 PDF 上下文")
        }

        for source in sources {
            guard let src = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                throw ConversionError.engine("读不出图片：\(source.lastPathComponent)")
            }
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(mediaBox)

            let margin: CGFloat = 24
            let avail = CGSize(width: pageSize.width - margin * 2, height: pageSize.height - margin * 2)
            let imageSize = CGSize(width: image.width, height: image.height)
            let scale = min(avail.width / imageSize.width, avail.height / imageSize.height)
            let drawSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
            let origin = CGPoint(
                x: (pageSize.width - drawSize.width) / 2,
                y: (pageSize.height - drawSize.height) / 2
            )
            ctx.draw(image, in: CGRect(origin: origin, size: drawSize))
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    static func write(
        image: CGImage,
        type: UTType,
        properties: [CFString: Any],
        destination: URL
    ) throws {
        guard let dest = CGImageDestinationCreateWithURL(
            destination as CFURL, type.identifier as CFString, 1, nil
        ) else {
            throw ConversionError.engine("无法创建输出：\(destination.lastPathComponent)")
        }
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ConversionError.engine("写出失败：\(destination.lastPathComponent)")
        }
    }

    private static func needsResize(_ source: CGImageSource, maxEdge: Int) -> Bool {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return false
        }
        let width = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
        return max(width, height) > maxEdge
    }
}
