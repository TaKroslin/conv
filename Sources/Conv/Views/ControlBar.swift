import SwiftUI
import ConvCore

/// 底部操作区：目标格式 + 上下文选项 + 主操作 + 批次进度。
/// 官方 Liquid Glass 容器，内部全是系统控件。
struct ControlBar: View {
    var namespace: Namespace.ID
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasPDFInput: Bool {
        model.items.contains { $0.sourceFormat == .pdf }
    }

    private var needsQuality: Bool {
        guard let target = model.target else { return false }
        return ImageIOEngine.isLossy(target) && !Format.videoFormats.contains(target)
    }

    private var needsDPI: Bool {
        hasPDFInput && model.target != nil && model.target != .pdf && model.target != .txt
    }

    private var formatBinding: Binding<Format> {
        Binding(
            get: { model.target ?? model.targets.first ?? .pdf },
            set: { model.setTarget($0) }
        )
    }

    var body: some View {
        VStack(spacing: 8) {
            statusLine

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 14) {
                    targetPicker

                    if needsQuality { qualityControl }
                    if needsDPI { dpiControl }

                    Spacer(minLength: 8)

                    if model.isConverting {
                        ProgressView(value: Double(model.progressDone),
                                     total: Double(max(model.progressTotal, 1)))
                            .frame(width: 110)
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

    /// 目标格式：系统 Picker；没有可用目标时给行内解释，而不是空白或弹窗
    @ViewBuilder
    private var targetPicker: some View {
        if model.targets.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                Text(explanationForEmptyTargets)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("目标格式", selection: formatBinding) {
                ForEach(model.targets, id: \.self) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
    }

    private var explanationForEmptyTargets: String {
        if model.items.isEmpty {
            return "先添加文件"
        }
        return "这些文件没有共同支持的输出格式，请移出部分文件后重试"
    }

    private var statusText: String? {
        if let announcement = model.announcement { return announcement }
        if model.skippedCount > 0, !model.isConverting {
            return "将跳过 \(model.skippedCount) 个不支持 \(model.target?.displayName ?? "") 的文件"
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

    private var qualityControl: some View {
        HStack(spacing: 6) {
            Text("质量").font(.callout).foregroundStyle(.secondary)
            Slider(value: Binding(
                get: { model.options.imageQuality },
                set: { model.options.imageQuality = $0 }
            ), in: 0.3...1.0)
            .frame(width: 100)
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
