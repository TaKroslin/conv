import Foundation
import UniformTypeIdentifiers

/// 目标/源格式。原生能写的走 ImageIO / PDFKit，写不了的交给 CLI 兜底。
public enum Format: String, CaseIterable, Sendable {
    // 图像
    case heic, jpeg, png, tiff, bmp, gif, avif, jp2
    // 文档
    case pdf, txt, md, html, rtf
    // Office
    case docx, xlsx, pptx, doc, xls, ppt, odt, ods
    // 仅 CLI 可写
    case webp, jxl, ico, psd
    // 音频
    case m4a, mp3, wav, aac, flac, ogg, opus, aiff
    // 视频
    case mp4, mov, mkv, webm, avi, m4v, ts
    // 电子书（仅 CLI）
    case epub, mobi, azw3

    public var fileExtension: String { rawValue }

    public var utType: UTType? {
        switch self {
        case .heic: return .heic
        case .jpeg: return .jpeg
        case .png: return .png
        case .tiff: return .tiff
        case .bmp: return .bmp
        case .gif: return .gif
        case .avif: return UTType("public.avif")
        case .jp2: return UTType("public.jpeg-2000")
        case .pdf: return .pdf
        case .txt: return .plainText
        case .md: return UTType("net.daringfireball.markdown")
        case .html: return .html
        case .rtf: return .rtf
        case .docx: return UTType("org.openxmlformats.wordprocessingml.document")
        case .xlsx: return UTType("org.openxmlformats.spreadsheetml.sheet")
        case .pptx: return UTType("org.openxmlformats.presentationml.presentation")
        case .doc: return UTType("com.microsoft.word.doc")
        case .xls: return UTType("com.microsoft.excel.xls")
        case .ppt: return UTType("com.microsoft.powerpoint.ppt")
        case .odt: return UTType("org.oasis-open.opendocument.text")
        case .ods: return UTType("org.oasis-open.opendocument.spreadsheet")
        case .webp: return UTType("org.webmproject.webp")
        case .jxl: return UTType("public.jpeg-xl")
        case .ico: return UTType("com.microsoft.ico")
        case .psd: return UTType("com.adobe.photoshop-image")
        case .m4a: return .mpeg4Audio
        case .mp3: return .mp3
        case .wav: return .wav
        case .aac: return UTType("public.aac-audio")
        case .flac: return UTType("org.xiph.flac")
        case .ogg: return UTType("org.xiph.ogg-audio")
        case .opus: return UTType("org.xiph.opus")
        case .aiff: return UTType("public.aiff-audio")
        case .mp4: return .mpeg4Movie
        case .mov: return .quickTimeMovie
        case .mkv: return UTType("org.matroska.mkv")
        case .webm: return UTType("org.webmproject.webm")
        case .avi: return UTType("public.avi")
        case .m4v: return UTType("com.apple.m4v-video")
        case .ts: return UTType("public.mpeg-2-transport-stream")
        case .epub: return UTType("org.idpf.epub-container")
        case .mobi: return UTType("com.amazon.mobi")
        case .azw3: return UTType("com.amazon.azw3")
        }
    }

    public var displayName: String {
        switch self {
        case .heic: return "HEIC"
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .tiff: return "TIFF"
        case .bmp: return "BMP"
        case .gif: return "GIF"
        case .avif: return "AVIF"
        case .jp2: return "JPEG 2000"
        case .pdf: return "PDF"
        case .txt: return "TXT"
        case .md: return "Markdown"
        case .html: return "HTML"
        case .rtf: return "RTF"
        case .docx: return "Word"
        case .xlsx: return "Excel"
        case .pptx: return "PowerPoint"
        case .doc: return "Word 97"
        case .xls: return "Excel 97"
        case .ppt: return "PPT 97"
        case .odt: return "ODT"
        case .ods: return "ODS"
        case .webp: return "WebP"
        case .jxl: return "JPEG XL"
        case .ico: return "ICO"
        case .psd: return "PSD"
        case .m4a: return "M4A"
        case .mp3: return "MP3"
        case .wav: return "WAV"
        case .aac: return "AAC"
        case .flac: return "FLAC"
        case .ogg: return "OGG"
        case .opus: return "Opus"
        case .aiff: return "AIFF"
        case .mp4: return "MP4"
        case .mov: return "MOV"
        case .mkv: return "MKV"
        case .webm: return "WebM"
        case .avi: return "AVI"
        case .m4v: return "M4V"
        case .ts: return "TS"
        case .epub: return "EPUB"
        case .mobi: return "MOBI"
        case .azw3: return "AZW3"
        }
    }

    /// 原生 ImageIO 能写出的格式
    public static let imageIOOutputs: Set<Format> = [
        .heic, .jpeg, .png, .tiff, .bmp, .gif, .avif, .jp2,
    ]

    /// 能作为「多张图 → 一个 PDF」来源的
    public static let imageInputs: Set<Format> = imageIOOutputs.union([.webp, .jxl, .ico, .psd])

    public static let officeInputs: Set<Format> = [
        .docx, .doc, .xlsx, .xls, .pptx, .ppt, .odt, .ods,
    ]

    public static let textInputs: Set<Format> = [.md, .txt, .html, .rtf]

    public static let audioFormats: Set<Format> = [
        .m4a, .mp3, .wav, .aac, .flac, .ogg, .opus, .aiff,
    ]

    public static let videoFormats: Set<Format> = [
        .mp4, .mov, .mkv, .webm, .avi, .m4v, .ts,
    ]

    /// AVFoundation 原生能导出的音频容器（其余走 ffmpeg）
    public static let nativeAudioOutputs: Set<Format> = [.m4a]
    /// AVFoundation 原生能转的视频容器
    public static let nativeVideoOutputs: Set<Format> = [.mp4, .mov, .m4v]

    public static let ebookInputs: Set<Format> = [.epub, .mobi, .azw3]
    public static let ebookOutputs: Set<Format> = [.epub, .mobi, .azw3]

    /// 从文件扩展名判定源格式
    public static func from(extension ext: String) -> Format? {
        let lower = ext.lowercased()
        if lower == "jpg" { return .jpeg }
        if lower == "htm" { return .html }
        return Format(rawValue: lower)
    }

    public static func from(url: URL) -> Format? {
        let type = UTType(filenameExtension: url.pathExtension)
        if let t = type, let match = Format.allCases.first(where: { $0.utType == t }) {
            return match
        }
        return from(extension: url.pathExtension)
    }
}

/// 一组源文件能转成哪些目标格式。
public struct CapabilityMatrix: Sendable {
    public init() {}

    /// 判断「这批源格式」能否转到 target；返回建议的引擎族，nil 表示不支持。
    public func route(from inputs: [Format], to target: Format, tools: ToolAvailability) -> EngineKind? {
        guard !inputs.isEmpty else { return nil }
        // 单文件、且目标就是它自己的格式 → 转了也没有意义
        if inputs.count == 1, inputs[0] == target { return nil }
        let kinds = Set(inputs.map { kind(of: $0) })

        // 电子书：整批都必须是电子书格式，且本机装了 calibre
        if Format.ebookOutputs.contains(target),
           inputs.allSatisfy({ Format.ebookInputs.contains($0) }),
           tools.hasEbookConvert {
            return .cli
        }

        switch target {
        case .pdf:
            if kinds == [.image] { return .imageIO }             // 多图合一个 PDF / 单图转 PDF
            if kinds == [.pdf] { return inputs.count > 1 ? .pdf : nil }  // 多份 PDF 合并
            if kinds == [.text] { return .textPDF }
            if kinds == [.office] { return tools.hasLibreOffice ? .office : nil }
        case .txt:
            if kinds == [.image] || kinds == [.pdf] { return .visionOCR }
            if kinds == [.text] { return nil }                    // 文本转文本没有意义
        case .png, .jpeg, .tiff, .heic, .bmp, .gif, .avif, .jp2:
            if kinds == [.pdf] { return .pdf }
            if kinds == [.image] { return .imageIO }
        case .webp, .jxl, .ico, .psd:
            if kinds == [.image], tools.hasMagick { return .cli }
            if kinds == [.pdf], tools.hasMagick { return .cli }
        case .m4a:
            // 视频/音频 → M4A：AVFoundation 原生导出（含从视频抽音轨）
            if kinds == [.video] || kinds == [.audio] { return .media }
        case .mp3, .wav, .aac, .flac, .ogg, .opus, .aiff:
            if kinds == [.video] || kinds == [.audio] {
                return tools.hasFFmpeg ? .ffmpeg : nil
            }
        case .mp4, .mov, .m4v:
            if kinds == [.video] { return .media }
        case .mkv, .webm, .avi, .ts:
            if kinds == [.video] { return tools.hasFFmpeg ? .ffmpeg : nil }
        case .epub, .mobi, .azw3:
            return nil // 电子书只有当整批输入都是电子书时才允许（见上面的前置判断）
        case .md, .html, .rtf:
            return nil                                            // 不生成文本格式
        case .docx, .xlsx, .pptx, .doc, .xls, .ppt, .odt, .ods:
            return nil // 不生成 Office 文档
        }
        return nil
    }

    public enum SourceKind: Sendable { case image, pdf, text, office, ebook, audio, video, other }
    public enum EngineKind: Sendable { case imageIO, pdf, textPDF, visionOCR, office, media, ffmpeg, cli }

    public func kind(of format: Format) -> SourceKind {
        if Format.imageInputs.contains(format) { return .image }
        if format == .pdf { return .pdf }
        if Format.textInputs.contains(format) { return .text }
        if Format.officeInputs.contains(format) { return .office }
        if Format.ebookInputs.contains(format) { return .ebook }
        if Format.audioFormats.contains(format) { return .audio }
        if Format.videoFormats.contains(format) { return .video }
        return .other
    }

    /// 目标格式的唯一排序来源（菜单、并集、交集都从这里取，别再复制一份）
    public static let targetOrder: [Format] = [
        .pdf, .txt,
        .png, .jpeg, .tiff, .heic, .bmp, .gif, .avif, .jp2,
        .webp, .jxl, .ico, .psd,
        .md, .html, .rtf,
        .mp4, .mov, .m4v, .mkv, .webm, .avi, .ts,
        .m4a, .mp3, .wav, .aac, .flac, .ogg, .opus, .aiff,
        .epub, .mobi, .azw3,
    ]

    /// 给定这批源文件，列出所有可选目标格式（保持菜单顺序稳定）
    public func targets(for inputs: [Format], tools: ToolAvailability) -> [Format] {
        Self.targetOrder.filter { route(from: inputs, to: $0, tools: tools) != nil }
    }
}

/// 本机可用性探测（Homebrew / Applications 里的外部引擎）
public struct ToolAvailability: Sendable, Equatable {
    public var hasMagick: Bool
    public var hasEbookConvert: Bool
    public var hasLibreOffice: Bool
    public var hasFFmpeg: Bool

    public init(
        hasMagick: Bool = false,
        hasEbookConvert: Bool = false,
        hasLibreOffice: Bool = false,
        hasFFmpeg: Bool = false
    ) {
        self.hasMagick = hasMagick
        self.hasEbookConvert = hasEbookConvert
        self.hasLibreOffice = hasLibreOffice
        self.hasFFmpeg = hasFFmpeg
    }

    public static func probe() -> ToolAvailability {
        ToolAvailability(
            hasMagick: ToolLocator.find("magick") != nil,
            hasEbookConvert: ToolLocator.find("ebook-convert") != nil,
            hasLibreOffice: ToolLocator.libreOffice != nil,
            hasFFmpeg: ToolLocator.find("ffmpeg") != nil
        )
    }
}
