import Foundation

/// 路由 + 执行。所有方法 nonisolated，跑在协作线程池上，不阻塞主线程。
public final class Converter: @unchecked Sendable {

    public let tools: ToolAvailability
    private let matrix = CapabilityMatrix()

    public init(tools: ToolAvailability = .probe()) {
        self.tools = tools
    }

    /// 这批文件能转成哪些格式（用于格式菜单）。混合类型取「并集」，
    /// 转换时按类型分组各自处理，无法处理的文件单独报错。
    public func targets(for urls: [URL]) -> [Format] {
        let formats = urls.compactMap(Format.from(url:))
        guard formats.count == urls.count, !formats.isEmpty else { return [] }
        var candidates = Set<Format>()
        for group in grouped(formats) {
            candidates.formUnion(matrix.targets(for: group, tools: tools))
        }
        return CapabilityMatrix.targetOrder.filter { candidates.contains($0) }
    }

    /// 单个文件自己可选的目标格式（用于「交集 / 将跳过」的判断）
    public func targets(forSingle url: URL) -> [Format] {
        guard let format = Format.from(url: url) else { return [] }
        return matrix.targets(for: [format], tools: tools)
    }

    /// 单个文件能否转到 target
    public func canConvert(_ url: URL, to target: Format) -> Bool {
        guard let format = Format.from(url: url) else { return false }
        return matrix.route(from: [format], to: target, tools: tools) != nil
    }

    private func grouped(_ formats: [Format]) -> [[Format]] {
        var buckets: [String: [Format]] = [:]
        for format in formats {
            let key = "\(matrix.kind(of: format))"
            buckets[key, default: []].append(format)
        }
        return Array(buckets.values)
    }

    /// 默认建议目标格式：取矩阵第一个（PDF 优先）
    public func suggestedTarget(for urls: [URL]) -> Format? {
        targets(for: urls).first
    }

    public nonisolated func convert(
        urls: [URL],
        to target: Format,
        options: ConversionOptions,
        progress: @escaping @Sendable (Int, Int) -> Void,
        onFileDone: @escaping @Sendable (ConversionOutcome) -> Void = { _ in }
    ) async throws -> [ConversionOutcome] {
        let formats = urls.compactMap(Format.from(url:))
        guard formats.count == urls.count else {
            throw ConversionError.unsupported("有文件类型无法识别")
        }

        // 按源类型分组路由：混合批次里，各自走各自能走的路由
        var groups: [(CapabilityMatrix.EngineKind, [URL])] = []
        for (index, url) in urls.enumerated() {
            let format = formats[index]
            let engine = matrix.route(from: [format], to: target, tools: tools)
            if let engine {
                groups.append((engine, [url]))
            }
        }
        // 同引擎 + 同类型合并成一批（这样多图 → 一个 PDF 仍然成立）
        var merged: [(CapabilityMatrix.EngineKind, [URL], Format)] = []
        for (engine, groupURLs) in groups {
            guard let format = Format.from(url: groupURLs[0]) else { continue }
            if let idx = merged.firstIndex(where: { $0.0 == engine && $0.2 == format }) {
                merged[idx].1.append(contentsOf: groupURLs)
            } else {
                merged.append((engine, groupURLs, format))
            }
        }

        guard !merged.isEmpty else {
            throw ConversionError.unsupported("这批文件不支持转成 \(target.displayName)")
        }

        let total = urls.count
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    var outcomes: [ConversionOutcome] = []
                    var done = 0
                    for (engine, groupURLs, _) in merged {
                        let groupOutcomes = try Self.perform(
                            engine: engine,
                            urls: groupURLs,
                            target: target,
                            options: options,
                            onOutcome: onFileDone
                        ) { _, _ in
                            done += 1
                            progress(min(done, total), total)
                        }
                        outcomes.append(contentsOf: groupOutcomes)
                    }
                    continuation.resume(returning: outcomes)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - 执行

    static func perform(
        engine: CapabilityMatrix.EngineKind,
        urls: [URL],
        target: Format,
        options: ConversionOptions,
        onOutcome: (ConversionOutcome) -> Void = { _ in },
        progress: (Int, Int) -> Void
    ) throws -> [ConversionOutcome] {
        let total = urls.count
        var outcomes: [ConversionOutcome] = []

        switch engine {
        case .imageIO:
            if target == .pdf {
                let first = urls[0]
                let destination = OutputNaming.uniqueDestination(
                    for: first, target: .pdf, directory: options.outputDirectory
                )
                try ImageIOEngine.imagesToPDF(urls, destination: destination)
                let outcome = ConversionOutcome(source: first, outputs: [destination])
                onOutcome(outcome)
                progress(total, total)
                return [outcome]
            }
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: target, directory: options.outputDirectory
                )
                try ImageIOEngine.convert(source, to: target, options: options, destination: destination)
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }

        case .pdf:
            if target == .pdf {
                // 多个 PDF 合并
                let first = urls[0]
                let destination = OutputNaming.uniqueDestination(
                    for: first, target: .pdf, directory: options.outputDirectory
                )
                try PDFEngine.merge(urls, destination: destination)
                let outcome = ConversionOutcome(source: first, outputs: [destination])
                onOutcome(outcome)
                progress(total, total)
                return [outcome]
            }
            var existing = Set<String>()
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let directory = options.outputDirectory ?? source.deletingLastPathComponent()
                if target == .txt {
                    let destination = OutputNaming.uniqueDestination(
                        for: source, target: .txt, directory: options.outputDirectory
                    )
                    try PDFEngine.extractText(source, destination: destination)
                    let outcome = ConversionOutcome(source: source, outputs: [destination])
                    outcomes.append(outcome)
                    onOutcome(outcome)
                } else {
                    let outputs = try PDFEngine.renderPages(
                        source, to: target, options: options,
                        directory: directory, existing: &existing
                    )
                    let outcome = ConversionOutcome(source: source, outputs: outputs)
                    outcomes.append(outcome)
                    onOutcome(outcome)
                }
                progress(index + 1, total)
            }

        case .textPDF:
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: .pdf, directory: options.outputDirectory
                )
                try TextPDFEngine.convert(source, to: .pdf, destination: destination)
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }

        case .visionOCR:
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: .txt, directory: options.outputDirectory
                )
                try OCRVisionEngine.convert(source, options: options, destination: destination)
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }

        case .office:
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: .pdf, directory: options.outputDirectory
                )
                try OfficeEngine.toPDF(source, destination: destination)
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }

        case .media:
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: target, directory: options.outputDirectory
                )
                try MediaEngine.convert(source, to: target, options: options, destination: destination)
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }

        case .ffmpeg:
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: target, directory: options.outputDirectory
                )
                try CLIEngine.ffmpeg(source, to: target, options: options, destination: destination)
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }

        case .cli:
            for (index, source) in urls.enumerated() {
                if Task.isCancelled { throw ConversionError.cancelled }
                let destination = OutputNaming.uniqueDestination(
                    for: source, target: target, directory: options.outputDirectory
                )
                let sourceFormat = Format.from(url: source)
                if let sourceFormat, Format.ebookInputs.contains(sourceFormat) || Format.ebookOutputs.contains(target) {
                    try CLIEngine.ebook(source, to: target, destination: destination)
                } else {
                    try CLIEngine.magick(source, to: target, options: options, destination: destination)
                }
                let outcome = ConversionOutcome(source: source, outputs: [destination])
                outcomes.append(outcome)
                onOutcome(outcome)
                progress(index + 1, total)
            }
        }

        return outcomes
    }
}
