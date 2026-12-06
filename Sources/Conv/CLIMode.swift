import Foundation
import ConvCore

/// 无头模式，供构建期烟雾测试与自动化使用：
///   Conv --convert <file...> --to <ext> [--out <dir>]
///   Conv --targets <file...>          打印可选目标格式
///   Conv --version
enum CLIMode {

    struct Invocation {
        var inputs: [URL]
        var target: Format
        var outDir: URL?
        var ocrLanguages: [String] = ["zh-Hans", "en-US"]
        var dpi: Int = 150
        var quality: Double = 0.9
    }

    static func parse(_ arguments: [String]) -> Invocation? {
        var args = Array(arguments.dropFirst())
        guard !args.isEmpty else { return nil }

        if args.contains("--version") {
            print("conv 1.0 (ConvCore \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"))")
            exit(0)
        }
        if args.contains("--help") || args.contains("-h") {
            print("""
            Conv — 本地文件格式转换

              Conv --convert <file...> --to <ext> [--out <dir>] [--dpi N] [--quality 0.9]
              Conv --targets <file...>
              Conv --list
            """)
            exit(0)
        }
        if args.contains("--list") {
            print(Format.allCases.map(\.fileExtension).joined(separator: " "))
            exit(0)
        }

        if let index = args.firstIndex(of: "--targets") {
            let files = args[(index + 1)...].filter { !$0.hasPrefix("--") }
            let urls = files.map { URL(fileURLWithPath: $0) }
            let formats = urls.compactMap(Format.from(url:))
            guard formats.count == urls.count, !urls.isEmpty else {
                FileHandle.standardError.write(Data("有文件类型无法识别\n".utf8))
                exit(2)
            }
            let targets = CapabilityMatrix().targets(for: formats, tools: .probe())
            print(targets.map(\.fileExtension).joined(separator: " "))
            exit(0)
        }

        guard let convertIndex = args.firstIndex(of: "--convert") else { return nil }
        guard let toIndex = args.firstIndex(of: "--to"), toIndex > convertIndex,
              toIndex + 1 < args.count else {
            FileHandle.standardError.write(Data("缺少 --to <格式>\n".utf8))
            exit(2)
        }

        let formatString = args[toIndex + 1].lowercased()
        guard let target = Format.from(extension: formatString) else {
            FileHandle.standardError.write(Data("不认识的格式：\(formatString)\n".utf8))
            exit(2)
        }

        var inputs: [URL] = []
        var index = convertIndex + 1
        while index < args.count {
            let value = args[index]
            if value == "--to" { break }
            if value == "--out" { index += 2; continue }
            if value.hasPrefix("--") { break }
            inputs.append(URL(fileURLWithPath: value))
            index += 1
        }

        guard !inputs.isEmpty else {
            FileHandle.standardError.write(Data("缺少输入文件\n".utf8))
            exit(2)
        }

        var outDir: URL?
        if let outIndex = args.firstIndex(of: "--out"), outIndex + 1 < args.count {
            outDir = URL(fileURLWithPath: args[outIndex + 1], isDirectory: true)
        }

        var invocation = Invocation(inputs: inputs, target: target, outDir: outDir)
        if let dpiIndex = args.firstIndex(of: "--dpi"), dpiIndex + 1 < args.count,
           let dpi = Int(args[dpiIndex + 1]) {
            invocation.dpi = dpi
        }
        if let qualityIndex = args.firstIndex(of: "--quality"), qualityIndex + 1 < args.count,
           let quality = Double(args[qualityIndex + 1]) {
            invocation.quality = quality
        }
        return invocation
    }

    static func run(_ invocation: Invocation) -> Bool {
        let converter = Converter()
        var options = ConversionOptions()
        options.outputDirectory = invocation.outDir
        options.pdfDPI = invocation.dpi
        options.imageQuality = invocation.quality
        options.ocrLanguages = invocation.ocrLanguages

        let semaphore = DispatchSemaphore(value: 0)
        var success = true

        Task {
            do {
                let outcomes = try await converter.convert(
                    urls: invocation.inputs,
                    to: invocation.target,
                    options: options
                ) { _, _ in }
                for outcome in outcomes {
                    for output in outcome.outputs {
                        print(output.path)
                    }
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                FileHandle.standardError.write(Data(("conv: " + message + "\n").utf8))
                success = false
            }
            semaphore.signal()
        }

        semaphore.wait()
        return success
    }
}
