import Foundation

/// Office 文档 → PDF：本机没装 LibreOffice 时整条路由自动隐藏。
public enum OfficeEngine {

    public static func toPDF(_ source: URL, destination: URL) throws {
        guard let soffice = ToolLocator.libreOffice else {
            throw ConversionError.unsupported("需要本机安装 LibreOffice")
        }
        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory
            .appendingPathComponent("conv-office-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: workDir) }

        // 独立 profile，避免和正在运行的 LibreOffice GUI 抢锁
        let profile = URL(fileURLWithPath: "/tmp/conv-lo-profile", isDirectory: true)
        try? fileManager.createDirectory(at: profile, withIntermediateDirectories: true)

        try ProcessRunner.run(soffice, [
            "--headless",
            "--norestore",
            "--nolockcheck",
            "-env:UserInstallation=file://\(profile.path)",
            "--convert-to", "pdf",
            "--outdir", workDir.path,
            source.path,
        ])

        let produced = workDir
            .appendingPathComponent(source.deletingPathExtension().lastPathComponent)
            .appendingPathExtension("pdf")
        guard fileManager.fileExists(atPath: produced.path) else {
            throw ConversionError.engine("LibreOffice 没有产出 PDF：\(source.lastPathComponent)")
        }
        if fileManager.fileExists(atPath: destination.path) {
            try? fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: produced, to: destination)
    }
}

/// 兜底引擎：ImageIO 写不出的格式（webp/jxl/ico/psd）与电子书，走本机 CLI。
public enum CLIEngine {

    public static func magick(_ source: URL, to target: Format, options: ConversionOptions, destination: URL) throws {
        guard let magick = ToolLocator.magick else {
            throw ConversionError.unsupported("需要本机安装 ImageMagick（brew install imagemagick）")
        }
        var arguments = [source.path]
        if ImageIOEngine.isLossy(target) {
            let quality = Int((max(0.05, min(1.0, options.imageQuality)) * 100).rounded())
            arguments += ["-quality", String(quality)]
        }
        if let maxEdge = options.maxEdge {
            arguments += ["-resize", "\(maxEdge)x\(maxEdge)>"]
        }
        arguments.append(destination.path)
        try ProcessRunner.run(magick, arguments)
    }

    /// 系统没有的编码器（mp3 / flac / webm / mkv / avi / ts …）交给 ffmpeg
    public static func ffmpeg(_ source: URL, to target: Format, options: ConversionOptions, destination: URL) throws {
        guard let ffmpeg = ToolLocator.find("ffmpeg") else {
            throw ConversionError.unsupported("需要本机安装 ffmpeg（brew install ffmpeg）")
        }
        var arguments = ["-hide_banner", "-loglevel", "error", "-y", "-i", source.path]

        if Format.audioFormats.contains(target) {
            arguments += ["-vn"]
            if target != .wav, target != .aiff, target != .flac {
                let quality = max(0.1, min(1.0, options.imageQuality))
                arguments += ["-q:a", String(Int((quality * 4).rounded()) + 1)]
            }
        }
        arguments.append(destination.path)
        try ProcessRunner.run(ffmpeg, arguments)
    }

    public static func ebook(_ source: URL, to target: Format, destination: URL) throws {
        guard let convert = ToolLocator.ebookConvert else {
            throw ConversionError.unsupported("需要本机安装 calibre（ebook-convert）")
        }
        try ProcessRunner.run(convert, [source.path, destination.path])
    }
}
