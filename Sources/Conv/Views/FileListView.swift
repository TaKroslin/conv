import SwiftUI
import AppKit
import ConvCore

/// 转换队列：原生 List + 多选 + 拖拽排序 + Delete 删除 + 右键菜单。
/// 每行同时用图标和文字表达状态，不依赖颜色。
struct FileListView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            ForEach(model.items) { item in
                JobRow(item: item)
                    .tag(item.id)
                    .contextMenu { contextMenu(for: item) }
            }
            .onMove { offsets, destination in
                model.move(from: offsets, to: destination)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .onDeleteCommand {
            model.removeSelected()
        }
        .overlay {
            if model.items.isEmpty {
                Text("队列为空")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for item: JobItem) -> some View {
        Menu("目标格式") {
            let options = model.targets(for: item)
            if options.isEmpty {
                Text("没有可用格式")
            } else {
                ForEach(options, id: \.self) { format in
                    Button {
                        if model.selection.contains(item.id) {
                            model.setTarget(format, forSelection: model.selection)
                        } else {
                            model.setTarget(format, for: item.id)
                        }
                    } label: {
                        if item.target == format {
                            Label(format.displayName, systemImage: "checkmark")
                        } else {
                            Text(format.displayName)
                        }
                    }
                }
            }
        }
        .disabled(model.isConverting)

        if let output = item.outputs.first {
            Button("在访达中显示") { model.reveal(output) }
            Button("打开输出文件") { model.open(output) }
            Button("复制输出路径") { model.copyPath(output) }
            Divider()
            Button("重新转换") { model.convertAgain(item) }
                .disabled(model.isConverting)
        } else {
            Button("在访达中显示源文件") { model.reveal(item.source) }
                .disabled(item.status == .unsupported)
        }
        Divider()
        Button("从队列移除") { model.remove(id: item.id) }
            .disabled(model.isConverting)
    }
}

/// 单行：文件名（主）+ 技术信息（次）+ 状态（图标 + 文字）
struct JobRow: View {
    let item: JobItem
    @EnvironmentObject private var model: AppModel

    private var detailLine: String {
        let source = item.sourceFormat?.displayName ?? "未知格式"
        let target = item.target?.displayName ?? "未设格式"
        return "\(source)  →  \(target)"
    }

    private var outputLine: String? {
        guard let output = item.outputs.first else { return nil }
        let name = output.lastPathComponent
        return item.outputs.count > 1 ? "输出：\(name) 等 \(item.outputs.count) 个文件" : "输出：\(name)"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.source.path))
                .resizable()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.source.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(detailLine)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let outputLine {
                    Text(outputLine)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            if item.status == .processing {
                ProgressView()
                    .controlSize(.small)
            }

            Label(item.status.label, systemImage: item.status.symbolName)
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(statusColor)
                .lineLimit(1)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.source.lastPathComponent)，\(item.status.label)")
    }

    private var statusColor: Color {
        switch item.status {
        case .failed: return .red
        case .unsupported: return .secondary
        case .cancelled: return .secondary
        case .completed: return .green
        default: return .secondary
        }
    }
}
