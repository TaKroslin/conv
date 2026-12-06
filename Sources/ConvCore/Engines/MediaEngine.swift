import Foundation
import AVFoundation
import UniformTypeIdentifiers

/// 音视频：AVFoundation 原生导出。能覆盖 mp4 / mov / m4v 转码与「从视频抽音轨为 m4a」；
/// mp3 / flac / webm / mkv 等编码器不在系统里，走 ffmpeg。
public enum MediaEngine {

    public static func convert(
        _ source: URL,
        to target: Format,
        options: ConversionOptions,
        destination: URL
    ) throws {
        let asset = AVURLAsset(url: source)
        guard asset.tracks(withMediaType: .audio).count > 0 ||
              asset.tracks(withMediaType: .video).count > 0 else {
            throw ConversionError.engine("读不出音视频轨道：\(source.lastPathComponent)")
        }

        let isAudioTarget = Format.audioFormats.contains(target)
        let preset: String
        let fileType: AVFileType

        if isAudioTarget {
            // 视频/音频 → m4a：AVAssetExportPresetAppleM4A 会丢掉视频轨，等于抽音轨
            preset = AVAssetExportPresetAppleM4A
            fileType = .m4a
        } else {
            preset = AVAssetExportPresetHighestQuality
            switch target {
            case .mov: fileType = .mov
            case .m4v: fileType = .m4v
            default: fileType = .mp4
            }
        }

        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ConversionError.engine("无法创建导出会话（\(preset)）")
        }
        guard session.supportedFileTypes.contains(fileType) else {
            throw ConversionError.unsupported("这个文件无法导出为 \(target.displayName)")
        }

        session.shouldOptimizeForNetworkUse = true
        if !isAudioTarget, session.canPerformMultiplePassesOverSourceMediaData {
            session.canPerformMultiplePassesOverSourceMediaData = true
        }

        try run(session, to: destination, as: fileType)
    }

    // MARK: - 导出（同步桥接异步 API）

    private static func run(_ session: AVAssetExportSession, to destination: URL, as fileType: AVFileType) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }

        let semaphore = DispatchSemaphore(value: 0)
        var failure: Error?

        if #available(macOS 15.0, *) {
            Task {
                do {
                    try await session.export(to: destination, as: fileType)
                } catch {
                    failure = error
                }
                semaphore.signal()
            }
        } else {
            session.outputURL = destination
            session.outputFileType = fileType
            session.exportAsynchronously {
                if session.status == .failed {
                    failure = session.error
                }
                semaphore.signal()
            }
        }

        semaphore.wait()

        if let failure {
            throw ConversionError.engine(failure.localizedDescription)
        }
        guard FileManager.default.fileExists(atPath: destination.path) else {
            throw ConversionError.engine("导出没有产出文件")
        }
    }

}
