import SwiftUI
import ConvCore

/// 底部操作区：先选一个格式 →「应用到所选/全部」→ 每个文件各自转换。
/// 官方 Liquid Glass 容器，内部全是系统控件。
struct ControlBar: View {
    var namespace: Namespace.ID
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasPDFInput: Bool {
        model.items.contains { $0.sourceFormat == .pdf }
    }

    private var needsQuality: Bool {
        model.items.contains { item in
            guard let target = item.target else { return false }
            return ImageIOEngine.isLossy(target) && !Format.videoFormats.contains(target)
        }
    }

    private var needsDPI: Bool {
        hasPDFInput && model.items.contains { item in
            guard let target = item.target else { return false }
            return target != .pdf && target != .txt
        }
    }

    private var draftBinding: Binding<Format> {
        Binding(
            get: { model.draftTarget ?? model.availableTargets.first ?? .pdf },
            set: { model.draftTarget = $0 }
        )
    }

    var body: some View {
        VStack(spacing: 8) {
            statusLine

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    targetPicker

                    applyButton

                    if needsQuality { qualityControl }
                    if needsDPI { dpiControl }

                    Spacer(minLength: 8)

                    if model.isConverting {
                        ProgressView(value: Double(model.progressDone),
                                     total: Double(max(model.progressTotal, 1)))
                            .frame(width: 100)
                        Button("取消") { model.cancel() }
                            .buttonStyle(.glass)
                            .keyboardShortcut(.cancelAction)
                    } else {
                        Button("转换") { model.startConversion() }
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                            .disabled(!model.canConvert)
                            .keyboardShortcut(.return, modifiers: .command)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
                .glassEffectID("control-bar", in: namespace)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .animation(reduceMotion ? nil : .default, value: model.isConverting)
    }

    /// 只显示一条状态：公告 > 未设置/不支持数量 > 批次汇总
    private var statusText: String? {
        if let announcement = model.announcement { return announcement }
        if model.skippedCount > 0, !model.isConverting {
            return "\(model.skippedCount) 个文件还没设格式或格式不支持"
        }
        if !model.batchSummary.isEmpty { return model.batchSummary }
        return nil
    }

    @ViewBuilder
    private var statusLine: some View {
        if let statusText {
            HStack(spacing: 6) {
                Text(statusText)
                Spacer(minLength: 0)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var targetPicker: some View {
        if model.availableTargets.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                Text(model.items.isEmpty ? "先添加文件" : "这些文件没有可用的输出格式")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("目标格式", selection: draftBinding) {
                ForEach(model.availableTargets, id: \.self) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
    }

    /// 把当前格式写到所选（无选择时全部）
    @ViewBuilder
    private var applyButton: some View {
        Button {
            model.applyDraftTarget()
        } label: {
            Text("应用到\(model.scopeDescription)")
                .font(.callout)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(model.draftTarget == nil || model.availableTargets.isEmpty || model.isConverting)
        .help("把左边的格式写到\(model.scopeDescription)")
    }

    private var qualityControl: some View {
        HStack(spacing: 6) {
            Text("质量").font(.callout).foregroundStyle(.secondary)
            Slider(value: Binding(
                get: { model.options.imageQuality },
                set: { model.options.imageQuality = $0 }
            ), in: 0.3...1.0)
            .frame(width: 92)
            .controlSize(.small)
            Text("\(Int(model.options.imageQuality * 100))")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 24, alignment: .trailing)
        }
    }

    private var dpiControl: some View {
        Picker("分辨率", selection: Binding(
            get: { model.options.pdfDPI },
            set: { model.options.pdfDPI = $0 }
        )) {
            Text("72").tag(72)
            Text("150").tag(150)
            Text("300").tag(300)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
