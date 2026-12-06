import SwiftUI
import ConvCore

/// 原生 Inspector：选中文件的真实元数据 + 输出信息 + 结果操作。
/// 只用 LabeledContent / Button / ScrollView，不画卡片。
struct InspectorView: View {
    @EnvironmentObject private var model: AppModel
    @State private var fields: [MetadataField] = []
    @State private var isLoading = false

    private var item: JobItem? { model.inspectedItem }

    var body: some View {
        Group {
            if let item {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(item)

                        if !item.outputs.isEmpty {
                            outputSection(item)
                        }

                        metadataSection

                        Divider()

                        actions(item)
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView("未选择文件", systemImage: "sidebar.right")
            }
        }
        .frame(minWidth: 250, idealWidth: 280)
        .task(id: item?.id) { await load() }
    }

    private func header(_ item: JobItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.source.path))
                .resizable()
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.source.lastPathComponent)
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Text(item.status.label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func outputSection(_ item: JobItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("输出")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(item.outputs, id: \.self) { output in
                LabeledContent("文件", value: output.lastPathComponent)
                HStack(spacing: 10) {
                    Button("显示") { model.reveal(output) }
                        .controlSize(.small)
                    Button("打开") { model.open(output) }
                        .controlSize(.small)
                    Button("复制路径") { model.copyPath(output) }
                        .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("文件信息")
                .font(.caption)
                .foregroundStyle(.secondary)
            if isLoading {
                ProgressView().controlSize(.small)
            } else if fields.isEmpty {
                Text("没有可读取的元数据")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(fields) { field in
                    LabeledContent(field.label, value: field.value)
                }
            }
        }
    }

    private func actions(_ item: JobItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("在访达中显示源文件") { model.reveal(item.source) }
                .controlSize(.small)
            Button("快速查看") { model.quickLookSelection() }
                .controlSize(.small)
                .disabled(item.status == .unsupported)
            Button("重新转换") { model.convertAgain(item) }
                .controlSize(.small)
                .disabled(model.isConverting)
        }
    }

    private func load() async {
        guard let item else {
            fields = []
            return
        }
        isLoading = true
        let loaded = await MetadataReader.read(item.source)
        if item.id == self.item?.id {
            fields = loaded
        }
        isLoading = false
    }
}
