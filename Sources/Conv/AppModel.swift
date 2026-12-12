import SwiftUI
import Combine
import AppKit
import UniformTypeIdentifiers
import ConvCore

/// 输出位置策略
public enum OutputMode: String, CaseIterable, Identifiable, Sendable {
    case sourceFolder
    case fixedFolder
    case askEveryTime

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .sourceFolder: return "与源文件同目录"
        case .fixedFolder: return "固定文件夹"
        case .askEveryTime: return "每次询问"
        }
    }
}

/// 队列的唯一状态源：每个文件有自己的目标格式，可多选后批量设置。
@MainActor
final class AppModel: ObservableObject {

    // MARK: 队列

    @Published var items: [JobItem] = []
    @Published var selection: Set<JobItem.ID> = []

    // MARK: 目标与选项

    /// 底部格式选择器的值（点「应用」后才写到文件上）
    @Published var draftTarget: Format?
    /// 这批文件所有可能的目标格式
    @Published var availableTargets: [Format] = []
    @Published var options = ConversionOptions()
    @Published var outputMode: OutputMode = .sourceFolder {
        didSet { defaults.set(outputMode.rawValue, forKey: Keys.outputMode) }
    }

    // MARK: 状态

    @Published var isConverting = false
    @Published var progressDone = 0
    @Published var progressTotal = 0
    @Published var lastError: String?
    @Published var announcement: String?
    @Published var isDropTargeted = false
    @Published var showingSettings = false
    @Published var confirmingClear = false
    @Published var showingInspector = false

    let tools: ToolAvailability
    let converter: Converter

    private var runTask: Task<Void, Never>?
    private var queueUndo: [[JobItem]] = []
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let target = "conv.lastTarget"
        static let quality = "conv.quality"
        static let dpi = "conv.dpi"
        static let ocr = "conv.ocrLanguages"
        static let outputMode = "conv.outputMode"
        static let outputDirectory = "conv.outputDirectory"
        static let maxEdge = "conv.maxEdge"
    }

    init() {
        let availability = ToolAvailability.probe()
        self.tools = availability
        self.converter = Converter(tools: availability)
        restorePreferences()
    }

    // MARK: - 偏好

    private func restorePreferences() {
        if let raw = defaults.string(forKey: Keys.outputMode),
           let mode = OutputMode(rawValue: raw) {
            outputMode = mode
        }
        if let path = defaults.string(forKey: Keys.outputDirectory), !path.isEmpty {
            options.outputDirectory = URL(fileURLWithPath: path, isDirectory: true)
        }
        if defaults.object(forKey: Keys.quality) != nil {
            options.imageQuality = defaults.double(forKey: Keys.quality)
        }
        if defaults.object(forKey: Keys.dpi) != nil {
            options.pdfDPI = defaults.integer(forKey: Keys.dpi)
        }
        if let langs = defaults.stringArray(forKey: Keys.ocr), !langs.isEmpty {
            options.ocrLanguages = langs
        }
        if defaults.object(forKey: Keys.maxEdge) != nil {
            let edge = defaults.integer(forKey: Keys.maxEdge)
            options.maxEdge = edge == 0 ? nil : edge
        }
    }

    func persistPreferences() {
        defaults.set(Int(options.imageQuality * 100), forKey: Keys.quality)
        defaults.set(options.pdfDPI, forKey: Keys.dpi)
        defaults.set(options.ocrLanguages, forKey: Keys.ocr)
        defaults.set(options.maxEdge ?? 0, forKey: Keys.maxEdge)
        defaults.set(options.outputDirectory?.path ?? "", forKey: Keys.outputDirectory)
        if let draftTarget { defaults.set(draftTarget.rawValue, forKey: Keys.target) }
    }

    private var savedTarget: Format? {
        guard let raw = defaults.string(forKey: Keys.target) else { return nil }
        return Format(rawValue: raw)
    }

    // MARK: - 派生状态

    /// 已经设了目标、且引擎支持的文件
    var convertibleItems: [JobItem] {
        items.filter { item in
            guard let target = item.target else { return false }
            return converter.canConvert(item.source, to: target)
        }
    }

    var canConvert: Bool {
        !isConverting && !convertibleItems.isEmpty
    }

    var supportedCount: Int { convertibleItems.count }

    /// 未设置目标，或目标不被支持的
    var skippedCount: Int { items.count - supportedCount }

    var completedCount: Int { items.filter { $0.status == .completed }.count }

    var failedCount: Int {
        items.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
    }

    var batchSummary: String {
        if isConverting {
            return "正在转换 \(progressDone) / \(max(progressTotal, 1))"
        }
        if failedCount > 0 {
            return "\(completedCount) 个成功，\(failedCount) 个失败"
        }
        if completedCount > 0 {
            return "\(completedCount) 个文件已完成"
        }
        if skippedCount > 0, !items.isEmpty {
            return "\(skippedCount) 个文件还没设格式或格式不支持"
        }
        return ""
    }

    var selectionCount: Int { selection.count }

    var inspectedItem: JobItem? {
        if let id = selection.first, let item = items.first(where: { $0.id == id }) {
            return item
        }
        return items.first
    }

    // MARK: - 队列编辑

    func add(urls: [URL]) {
        var added: [JobItem] = []
        var unsupported = 0
        var seenInThisDrop = Set<URL>()

        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else { continue }
            guard Format.from(url: url) != nil else {
                unsupported += 1
                continue
            }
            if seenInThisDrop.contains(url.standardizedFileURL) { continue }
            seenInThisDrop.insert(url.standardizedFileURL)

            // 新文件默认沿用上次用的格式；不支持就取这个文件自己第一个可用格式
            var item = JobItem(source: url)
            let perFile = converter.targets(forSingle: url)
            if let saved = savedTarget, perFile.contains(saved) {
                item.target = saved
            } else {
                item.target = perFile.first
            }
            added.append(item)
        }

        guard !added.isEmpty else {
            if unsupported > 0 { lastError = "没有可识别的文件类型" }
            return
        }

        pushUndo()
        items.append(contentsOf: added)
        lastError = nil
        refreshTargets()
        refreshStatuses()
        announce("已添加 \(added.count) 个文件")
    }

    func removeSelected() {
        guard !selection.isEmpty, !isConverting else { return }
        pushUndo()
        items.removeAll { selection.contains($0.id) }
        selection.removeAll()
        refreshTargets()
    }

    func remove(id: JobItem.ID) {
        guard !isConverting else { return }
        pushUndo()
        items.removeAll { $0.id == id }
        selection.remove(id)
        refreshTargets()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        guard !isConverting else { return }
        pushUndo()
        items.move(fromOffsets: offsets, toOffset: destination)
    }

    func clearAll() {
        guard !isConverting else { return }
        pushUndo()
        items.removeAll()
        selection.removeAll()
        availableTargets = []
        draftTarget = nil
        lastError = nil
    }

    func selectAll() {
        selection = Set(items.map { $0.id })
    }

    // MARK: - 撤销

    private func pushUndo() {
        queueUndo.append(items)
        if queueUndo.count > 20 { queueUndo.removeFirst() }
    }

    var canUndoQueueChange: Bool { !queueUndo.isEmpty && !isConverting }

    func undoQueueChange() {
        guard let snapshot = queueUndo.popLast(), !isConverting else { return }
        items = snapshot
        selection = selection.intersection(Set(items.map { $0.id }))
        refreshTargets()
        refreshStatuses()
    }

    // MARK: - 目标格式

    /// 这批文件所有可能的目标格式（并集）
    func refreshTargets() {
        let urls = items.map { $0.source }
        availableTargets = converter.targets(for: urls)
        if draftTarget == nil || !(draftTarget.map { availableTargets.contains($0) } ?? false) {
            draftTarget = items.compactMap { $0.target }.first
                ?? savedTarget.flatMap { availableTargets.contains($0) ? $0 : nil }
                ?? availableTargets.first
        }
    }

    /// 每个文件自己的可用格式（右键/格式列用）
    func targets(for item: JobItem) -> [Format] {
        converter.targets(forSingle: item.source)
    }

    /// 把底部选择的格式写到「所选」或「全部」文件上
    func applyDraftTarget() {
        guard let draftTarget, !isConverting else { return }
        let scope = selection.isEmpty ? Set(items.map { $0.id }) : selection
        var applied = 0
        for index in items.indices where scope.contains(items[index].id) {
            items[index].target = draftTarget
            items[index].outputs = []
            items[index].status = converter.canConvert(items[index].source, to: draftTarget)
                ? .queued : .unsupported
            applied += 1
        }
        defaults.set(draftTarget.rawValue, forKey: Keys.target)
        announce("已为 \(applied) 个文件设置 \(draftTarget.displayName)")
    }

    /// 单个文件设置格式（列表内联菜单/右键）
    func setTarget(_ format: Format, for itemID: JobItem.ID) {
        guard !isConverting, let index = items.firstIndex(where: { $0.id == itemID }) else { return }
        items[index].target = format
        items[index].outputs = []
        items[index].status = converter.canConvert(items[index].source, to: format)
            ? .queued : .unsupported
        defaults.set(format.rawValue, forKey: Keys.target)
        refreshTargets()
    }

    /// 右键菜单：把格式应用到当前多选
    func setTarget(_ format: Format, forSelection ids: Set<JobItem.ID>) {
        guard !isConverting else { return }
        for index in items.indices where ids.contains(items[index].id) {
            items[index].target = format
            items[index].outputs = []
            items[index].status = converter.canConvert(items[index].source, to: format)
                ? .queued : .unsupported
        }
        defaults.set(format.rawValue, forKey: Keys.target)
        refreshTargets()
        announce("已为 \(ids.count) 个文件设置 \(format.displayName)")
    }

    var scopeDescription: String {
        selection.isEmpty ? "全部文件" : "所选 \(selection.count) 个文件"
    }

    /// 按每个文件自己的 target 刷新状态
    func refreshStatuses() {
        for index in items.indices {
            switch items[index].status {
            case .completed, .processing:
                continue
            default:
                guard let target = items[index].target else {
                    items[index].status = .unsupported
                    continue
                }
                items[index].status = converter.canConvert(items[index].source, to: target)
                    ? .queued : .unsupported
            }
        }
    }

    // MARK: - 转换

    func startConversion() {
        guard !isConverting, !items.isEmpty else { return }

        let convertible = convertibleItems
        guard !convertible.isEmpty else {
            lastError = "还没有可转换的文件：请为文件设置目标格式"
            return
        }

        if outputMode == .askEveryTime {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.message = "选择本次转换的输出文件夹"
            panel.prompt = "输出到这里"
            guard panel.runModal() == .OK, let directory = panel.url else { return }
            options.outputDirectory = directory
        }

        // 状态复位
        for index in items.indices {
            switch items[index].status {
            case .processing, .queued:
                items[index].status = converter.canConvert(
                    items[index].source,
                    to: items[index].target ?? .pdf
                ) ? .queued : .unsupported
            default:
                break
            }
        }

        isConverting = true
        progressDone = 0
        progressTotal = convertible.count
        lastError = nil
        persistPreferences()

        // 按目标格式分组（每个文件用自己的格式）
        var groups: [Format: [URL]] = [:]
        for item in convertible {
            guard let target = item.target else { continue }
            groups[target, default: []].append(item.source)
        }
        let opts = effectiveOptions()

        runTask = Task { [converter] in
            var done = 0
            for (target, urls) in groups {
                if Task.isCancelled { break }
                await MainActor.run {
                    for index in self.items.indices
                    where self.items[index].target == target && self.items[index].status != .completed {
                        self.items[index].status = .processing
                    }
                }
                do {
                    let outcomes = try await converter.convert(
                        urls: urls,
                        to: target,
                        options: opts,
                        progress: { _, _ in },
                        onFileDone: { outcome in
                            Task { @MainActor in self.markCompleted(outcome) }
                        }
                    )
                    await MainActor.run {
                        done += outcomes.count
                        self.progressDone = done
                        self.completeRemaining(in: target, outcomes: outcomes)
                    }
                } catch is CancellationError {
                    await MainActor.run { self.markCancelled() }
                    return
                } catch {
                    await MainActor.run {
                        self.failRemaining(in: target, message: (error as? LocalizedError)?.errorDescription
                                            ?? error.localizedDescription)
                    }
                }
            }
            await MainActor.run { self.finishBatch() }
        }
    }

    private func effectiveOptions() -> ConversionOptions {
        var opts = options
        switch outputMode {
        case .sourceFolder: opts.outputDirectory = nil
        case .fixedFolder: opts.outputDirectory = options.outputDirectory
        case .askEveryTime: break
        }
        return opts
    }

    private func markCompleted(_ outcome: ConversionOutcome) {
        guard let index = items.firstIndex(where: { $0.source == outcome.source }) else { return }
        items[index].outputs = outcome.outputs
        items[index].status = .completed
    }

    /// 合并类操作（多图 → 一个 PDF）只有第一条有输出，其余共享
    private func completeRemaining(in target: Format, outcomes: [ConversionOutcome]) {
        guard let shared = outcomes.first?.outputs else { return }
        for index in items.indices
        where items[index].target == target && items[index].status == .processing {
            items[index].status = .completed
            if items[index].outputs.isEmpty { items[index].outputs = shared }
        }
    }

    private func failRemaining(in target: Format, message: String) {
        for index in items.indices
        where items[index].target == target && items[index].status == .processing {
            items[index].status = .failed(message)
        }
        lastError = message
    }

    private func markCancelled() {
        for index in items.indices where items[index].status == .processing {
            items[index].status = .cancelled
        }
        isConverting = false
        runTask = nil
        announce("已取消，已完成的结果保留")
    }

    private func finishBatch() {
        guard isConverting else { return }
        for index in items.indices where items[index].status == .processing {
            items[index].status = .completed
        }
        isConverting = false
        runTask = nil
        announce("转换完成")
    }

    func cancel() {
        runTask?.cancel()
    }

    func convertAgain(_ item: JobItem) {
        guard !isConverting else { return }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].status = .queued
            items[index].outputs = []
        }
        startConversion()
    }

    // MARK: - 轻量提示

    private var announceTask: Task<Void, Never>?

    private func announce(_ text: String) {
        announcement = text
        announceTask?.cancel()
        announceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { announcement = nil }
        }
    }

    // MARK: - 面板

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "选择要转换的文件"
        if panel.runModal() == .OK {
            add(urls: panel.urls)
        }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "选择固定输出文件夹"
        if panel.runModal() == .OK {
            options.outputDirectory = panel.url
            outputMode = .fixedFolder
            persistPreferences()
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copyPath(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    private var mainWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.windows.first {
            $0.isVisible && $0.styleMask.contains(.titled)
        }
    }

    var windowWidth: Double {
        Double(mainWindow?.frame.width ?? 0)
    }

    /// 检查器展开不撑宽窗口
    func toggleInspector() {
        let window = mainWindow
        let widthBefore = window?.frame.width
        showingInspector.toggle()
        guard let window, let widthBefore else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard abs(window.frame.width - widthBefore) > 1 else { return }
            var frame = window.frame
            frame.size.width = widthBefore
            window.setFrame(frame, display: true, animate: true)
        }
    }

    func quickLookSelection() {
        let urls: [URL]
        if !selection.isEmpty {
            urls = items.filter { selection.contains($0.id) }
                .map { $0.outputs.first ?? $0.source }
        } else if let inspectedItem {
            urls = [inspectedItem.outputs.first ?? inspectedItem.source]
        } else {
            urls = []
        }
        guard !urls.isEmpty else { return }
        QuickLook.present(urls: urls)
    }
}
