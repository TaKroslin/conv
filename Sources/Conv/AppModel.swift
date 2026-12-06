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

/// 队列的唯一状态源：文件状态、批次进度、选择、撤销、偏好都在这里。
@MainActor
final class AppModel: ObservableObject {

    // MARK: 队列

    @Published var items: [JobItem] = []
    @Published var selection: Set<JobItem.ID> = []

    // MARK: 目标与选项

    @Published var targets: [Format] = []
    @Published var target: Format?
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

    // MARK: - 偏好持久化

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
        if let target { defaults.set(target.rawValue, forKey: Keys.target) }
    }

    // MARK: - 派生状态

    var canConvert: Bool {
        guard target != nil, !items.isEmpty, !isConverting else { return false }
        return supportedCount > 0
    }

    var supportedCount: Int {
        guard let target else { return 0 }
        return items.filter { converter.canConvert($0.source, to: target) }.count
    }

    var skippedCount: Int {
        guard target != nil else { return 0 }
        return items.count - supportedCount
    }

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
        return ""
    }

    var selectionCount: Int { selection.count }

    /// 当前选中（或用键盘/悬停唯一）的单项，供 Inspector 使用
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
            // 同一次拖放里的完全重复才去重；跨批次允许重复（用户可能想要不同参数的副本）
            if seenInThisDrop.contains(url.standardizedFileURL) { continue }
            seenInThisDrop.insert(url.standardizedFileURL)
            added.append(JobItem(source: url))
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
        targets = []
        target = nil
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

    // MARK: - 目标与状态

    func refreshTargets() {
        let urls = items.map { $0.source }
        let previous = target
        targets = converter.targets(for: urls)
        if let previous, targets.contains(previous) {
            target = previous
        } else if let saved = defaults.string(forKey: Keys.target),
                  let savedFormat = Format(rawValue: saved),
                  targets.contains(savedFormat),
                  // 记住的目标要「对这批文件足够有用」才复用，否则退回最通用的那个
                  supportRatio(for: savedFormat) >= 0.5 {
            target = savedFormat
        } else {
            target = targets.first
        }
        if let target { defaults.set(target.rawValue, forKey: Keys.target) }
    }

    func refreshStatuses() {
        guard let target else { return }
        for index in items.indices {
            switch items[index].status {
            case .completed, .processing:
                continue
            default:
                items[index].status = converter.canConvert(items[index].source, to: target)
                    ? .queued : .unsupported
            }
        }
    }

    private func supportRatio(for format: Format) -> Double {
        guard !items.isEmpty else { return 0 }
        let supported = items.filter { converter.canConvert($0.source, to: format) }.count
        return Double(supported) / Double(items.count)
    }

    func setTarget(_ format: Format) {
        target = format
        defaults.set(format.rawValue, forKey: Keys.target)
        refreshStatuses()
    }

    // MARK: - 转换

    func startConversion() {
        guard let target, !isConverting, !items.isEmpty else { return }
        let supportedItems = items.filter { converter.canConvert($0.source, to: target) }
        guard !supportedItems.isEmpty else {
            lastError = "当前没有文件支持转成 \(target.displayName)"
            return
        }

        // 「每次询问」：一批只问一次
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

        for index in items.indices {
            if case .completed = items[index].status { continue }
            items[index].outputs = []
            items[index].status = converter.canConvert(items[index].source, to: target)
                ? .queued : .unsupported
        }

        isConverting = true
        progressDone = 0
        progressTotal = supportedItems.count
        lastError = nil
        persistPreferences()

        let urls = supportedItems.map { $0.source }
        let opts = effectiveOptions()

        runTask = Task { [converter] in
            await MainActor.run {
                for index in self.items.indices where self.items[index].status == .queued {
                    self.items[index].status = .processing
                }
            }
            do {
                let outcomes = try await converter.convert(
                    urls: urls,
                    to: target,
                    options: opts,
                    progress: { done, total in
                        Task { @MainActor in
                            self.progressDone = done
                            self.progressTotal = total
                        }
                    },
                    onFileDone: { outcome in
                        Task { @MainActor in self.markCompleted(outcome) }
                    }
                )
                await MainActor.run { self.finishSuccessfully(outcomes: outcomes) }
            } catch is CancellationError {
                await MainActor.run { self.finishCancelled() }
            } catch {
                await MainActor.run {
                    self.finishWithError((error as? LocalizedError)?.errorDescription
                                         ?? error.localizedDescription)
                }
            }
        }
    }

    private func effectiveOptions() -> ConversionOptions {
        var opts = options
        switch outputMode {
        case .sourceFolder: opts.outputDirectory = nil
        case .fixedFolder: opts.outputDirectory = options.outputDirectory
        case .askEveryTime: break // 已在上面写入本次选择
        }
        return opts
    }

    private func markCompleted(_ outcome: ConversionOutcome) {
        guard let index = items.firstIndex(where: { $0.source == outcome.source }) else { return }
        items[index].outputs = outcome.outputs
        items[index].status = .completed
    }

    private func finishSuccessfully(outcomes: [ConversionOutcome]) {
        let sharedOutputs = outcomes.first?.outputs ?? []
        for index in items.indices where items[index].status == .processing {
            items[index].status = .completed
            if items[index].outputs.isEmpty { items[index].outputs = sharedOutputs }
        }
        isConverting = false
        runTask = nil
        announce("转换完成")
    }

    private func finishCancelled() {
        for index in items.indices where items[index].status == .processing {
            items[index].status = .cancelled
        }
        isConverting = false
        runTask = nil
        announce("已取消，已完成的结果保留")
    }

    private func finishWithError(_ message: String) {
        for index in items.indices where items[index].status == .processing {
            items[index].status = .failed(message)
        }
        isConverting = false
        runTask = nil
        lastError = message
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

    // MARK: - 轻量提示（系统文字，不弹窗）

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

    /// 检查器是「在现有窗口里滑出一列」，不是把窗口撑宽。
    /// SwiftUI 打开 inspector 时可能因最小内容宽度把窗口拉宽，这里记录切换前后的宽度并还原。
    private var mainWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.windows.first {
            $0.isVisible && $0.styleMask.contains(.titled)
        }
    }

    var windowWidth: Double {
        Double(mainWindow?.frame.width ?? 0)
    }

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
}
