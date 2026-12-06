import Foundation

/// GUI App 启动时 PATH 很窄（通常只有 /usr/bin:/bin），
/// 所以外部引擎一律走绝对路径探测，不依赖 PATH。
public enum ToolLocator {

    public static let searchPaths = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
    ]

    public static func find(_ name: String) -> URL? {
        for dir in searchPaths {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public static var libreOffice: URL? {
        let app = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/MacOS/soffice")
        if FileManager.default.isExecutableFile(atPath: app.path) { return app }
        return find("soffice")
    }

    public static var magick: URL? { find("magick") }
    public static var ebookConvert: URL? { find("ebook-convert") }

    /// 子进程通用环境：补齐 PATH，避免第三方工具互相找不到依赖
    public static var processEnvironment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = searchPaths.joined(separator: ":")
        env["PATH"] = (env["PATH"].map { "\(extra):\($0)" }) ?? extra
        return env
    }
}

public struct ProcessError: LocalizedError {
    public let command: String
    public let exitCode: Int32
    public let stderr: String

    public var errorDescription: String? {
        let msg = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if msg.isEmpty {
            return "\(command) 失败（exit \(exitCode)）"
        }
        return msg.count > 400 ? String(msg.prefix(400)) + "…" : msg
    }
}

public enum ProcessRunner {
    /// 同步执行外部命令并返回 stdout（stderr 在非 0 退出时抛错）
    @discardableResult
    public static func run(_ executable: URL, _ arguments: [String], allowFailure: Bool = false) throws -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ToolLocator.processEnvironment

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err

        try process.run()
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let stdout = String(data: outData, encoding: .utf8) ?? ""
        let stderr = String(data: errData, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 && !allowFailure {
            throw ProcessError(
                command: executable.lastPathComponent + " " + arguments.prefix(3).joined(separator: " "),
                exitCode: process.terminationStatus,
                stderr: stderr
            )
        }
        return stdout
    }
}
