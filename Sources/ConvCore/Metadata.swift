import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public struct MetadataField: Identifiable, Sendable, Hashable {
    public let label: String
    public let value: String
    public var id: String { label }
    public init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

/// 只读取真实可取的元数据，读不到就不显示（不估算、不编造）。
public enum MetadataReader {

    public static func read(_ url: URL) async -> [MetadataField] {
        var fields: [MetadataField] = []

        // 通用
        if let type = UTType(filenameExtension: url.pathExtension) {
            fields.append(MetadataField("类型", type.localizedDescription ?? url.pathExtension.uppercased()))
        }
        let resourceValues = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey])
        if let size = resourceValues?.fileSize {
            fields.append(MetadataField("大小", ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))
        }
        if let created = resourceValues?.creationDate {
            fields.append(MetadataField("创建时间", dateFormatter.string(from: created)))
        }
        if let modified = resourceValues?.contentModificationDate {
            fields.append(MetadataField("修改时间", dateFormatter.string(from: modified)))
        }

        let format = Format.from(url: url)

        if let format, Format.imageInputs.contains(format) {
            fields.append(contentsOf: imageFields(url))
        } else if format == .pdf {
            fields.append(contentsOf: pdfFields(url))
        } else if let format, Format.audioFormats.contains(format) || Format.videoFormats.contains(format) {
            fields.append(contentsOf: await mediaFields(url))
        }

        return fields
    }

    private static var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }

    // MARK: 图片

    private static func imageFields(_ url: URL) -> [MetadataField] {
        var fields: [MetadataField] = []
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return fields
        }
        if let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int {
            fields.append(MetadataField("分辨率", "\(width) × \(height)"))
        }
        if let dpiWidth = props[kCGImagePropertyDPIWidth] as? Double {
            fields.append(MetadataField("分辨率密度", "\(Int(dpiWidth)) DPI"))
        }
        if let colorModel = props[kCGImagePropertyColorModel] as? String {
            fields.append(MetadataField("色彩模型", colorModel))
        }
        if let orientation = props[kCGImagePropertyOrientation] as? Int {
            fields.append(MetadataField("方向", "\(orientation)"))
        }
        return fields
    }

    // MARK: PDF

    private static func pdfFields(_ url: URL) -> [MetadataField] {
        var fields: [MetadataField] = []
        guard let document = PDFDocument(url: url) else { return fields }
        fields.append(MetadataField("页数", "\(document.pageCount)"))
        if let page = document.page(at: 0) {
            let size = page.bounds(for: .mediaBox).size
            fields.append(MetadataField("页面尺寸", "\(Int(size.width)) × \(Int(size.height)) pt"))
        }
        if let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String,
           !title.isEmpty {
            fields.append(MetadataField("标题", title))
        }
        return fields
    }

    // MARK: 音视频

    private static func mediaFields(_ url: URL) async -> [MetadataField] {
        var fields: [MetadataField] = []
        let asset = AVURLAsset(url: url)

        if let duration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite {
                fields.append(MetadataField("时长", formatDuration(seconds)))
            }
        }

        if let videoTracks = try? await asset.loadTracks(withMediaType: .video),
           let track = videoTracks.first {
            if let size = try? await track.load(.naturalSize) {
                fields.append(MetadataField("画面尺寸", "\(Int(size.width)) × \(Int(size.height))"))
            }
            if let frameRate = try? await track.load(.nominalFrameRate), frameRate > 0 {
                fields.append(MetadataField("帧率", String(format: "%.2f fps", frameRate)))
            }
            if let descriptions = try? await track.load(.formatDescriptions),
               let first = descriptions.first {
                let codec = fourCharCode(CMFormatDescriptionGetMediaSubType(first))
                fields.append(MetadataField("视频编码", codec))
            }
        }

        if let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
           let track = audioTracks.first {
            if let descriptions = try? await track.load(.formatDescriptions),
               let first = descriptions.first {
                let codec = fourCharCode(CMFormatDescriptionGetMediaSubType(first))
                fields.append(MetadataField("音频编码", codec))
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee {
                    fields.append(MetadataField("采样率", "\(Int(asbd.mSampleRate)) Hz"))
                    fields.append(MetadataField("声道", "\(asbd.mChannelsPerFrame)"))
                    if asbd.mBitsPerChannel > 0 {
                        fields.append(MetadataField("位深", "\(asbd.mBitsPerChannel) bit"))
                    }
                }
            }
            if let bitrate = try? await track.load(.estimatedDataRate), bitrate > 0 {
                fields.append(MetadataField("音频码率", "\(Int(bitrate / 1000)) kbps"))
            }
        }

        return fields
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    private static func fourCharCode(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF),
        ]
        if bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) {
            return String(bytes: bytes, encoding: .ascii) ?? "未知"
        }
        return String(format: "0x%08X", code)
    }
}
