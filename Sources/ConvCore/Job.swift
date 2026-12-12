import Foundation

public struct ConversionOptions: Sendable {
    /// 0.3 – 1.0，仅对有损格式生效
    public var imageQuality: Double = 0.9
    /// 长边上限（像素），nil 表示保持原始尺寸
    public var maxEdge: Int? = nil
    /// PDF → 图片的渲染分辨率
    public var pdfDPI: Int = 150
    /// OCR 语言
    public var ocrLanguages: [String] = ["zh-Hans", "en-US"]
    /// 为 nil 时写回源文件所在目录
    public var outputDirectory: URL? = nil

    public init() {}
}

public enum ConversionError: LocalizedError {
    case unsupported(String)
    case engine(String)
    case cancelled
    case noOutput(String)

    public var errorDescription: String? {
        switch self {
        case .unsupported(let m): return m
        case .engine(let m): return m
        case .cancelled: return "已取消"
        case .noOutput(let m): return m
        }
    }
}

/// 输出文件命名：`<stem>.<ext>`，冲突时 `"<stem> 2.<ext>"` 递增。
public enum OutputNaming {
    public static func uniqueDestination(
        for source: URL,
        target: Format,
        directory: URL?,
        fileManager: FileManager = .default
    ) -> URL {
        let dir = directory ?? source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent
        var candidate = dir.appendingPathComponent(stem).appendingPathExtension(target.fileExtension)
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = dir
                .appendingPathComponent("\(stem) \(counter)")
                .appendingPathExtension(target.fileExtension)
            counter += 1
        }
        return candidate
    }

    /// 多页输出（如 PDF → PNG）用的命名，允许同批内继续避让
    public static func uniqueDestination(
        stem: String,
        target: Format,
        directory: URL,
        existing: inout Set<String>,
        fileManager: FileManager = .default
    ) -> URL {
        var candidate = directory.appendingPathComponent(stem).appendingPathExtension(target.fileExtension)
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) || existing.contains(candidate.path) {
            candidate = directory
                .appendingPathComponent("\(stem) \(counter)")
                .appendingPathExtension(target.fileExtension)
            counter += 1
        }
        existing.insert(candidate.path)
        return candidate
    }
}

/// 单个任务的状态。不依赖颜色表达，界面同时显示图标与文字。
public enum JobStatus: Sendable, Equatable {
    case queued
    case processing
    case completed
    case failed(String)
    case unsupported
    case cancelled

    public var label: String {
        switch self {
        case .queued: return "等待中"
        case .processing: return "正在转换"
        case .completed: return "已完成"
        case .failed: return "失败"
        case .unsupported: return "不支持"
        case .cancelled: return "已取消"
        }
    }

    public var symbolName: String {
        switch self {
        case .queued: return "clock"
        case .processing: return "arrow.triangle.2.circlepath"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .unsupported: return "minus.circle"
        case .cancelled: return "xmark.circle"
        }
    }
}

/// 队列里的一条任务
public struct JobItem: Identifiable, Sendable {
    public let id: UUID
    public let source: URL
    public let sourceFormat: Format?
    public var status: JobStatus
    public var outputs: [URL]
    /// 这个文件自己的目标格式（可以和其他文件不同）
    public var target: Format?

    public init(
        source: URL,
        target: Format? = nil,
        status: JobStatus = .queued,
        outputs: [URL] = []
    ) {
        self.id = UUID()
        self.source = source
        self.sourceFormat = Format.from(url: source)
        self.status = status
        self.outputs = outputs
        self.target = target
    }
}

public struct ConversionOutcome: Sendable {
    public let source: URL
    public let outputs: [URL]
    public init(source: URL, outputs: [URL]) {
        self.source = source
        self.outputs = outputs
    }
}
