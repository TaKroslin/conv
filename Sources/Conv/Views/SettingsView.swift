import SwiftUI
import ConvCore

/// 设置：系统 Form（grouped），和「系统设置」一致的观感
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("输出位置") {
                Picker("保存到", selection: Binding(
                    get: { model.outputMode },
                    set: { model.outputMode = $0 }
                )) {
                    ForEach(OutputMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                if model.outputMode == .fixedFolder {
                    HStack {
                        Text(model.options.outputDirectory?.path ?? "尚未选择文件夹")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("选择…") { model.chooseOutputDirectory() }
                            .controlSize(.small)
                    }
                }
            }

            Section("图片") {
                Picker("长边上限", selection: Binding(
                    get: { model.options.maxEdge ?? 0 },
                    set: { model.options.maxEdge = $0 == 0 ? nil : $0 }
                )) {
                    Text("原始").tag(0)
                    Text("2048 px").tag(2048)
                    Text("4096 px").tag(4096)
                }
                Picker("PDF 渲染分辨率", selection: Binding(
                    get: { model.options.pdfDPI },
                    set: { model.options.pdfDPI = $0 }
                )) {
                    Text("72 DPI").tag(72)
                    Text("150 DPI").tag(150)
                    Text("300 DPI").tag(300)
                }
            }

            Section("OCR") {
                Picker("识别语言", selection: Binding(
                    get: { model.options.ocrLanguages.joined(separator: "+") },
                    set: { model.options.ocrLanguages = $0.components(separatedBy: "+") }
                )) {
                    Text("中文 + 英文").tag("zh-Hans+en-US")
                    Text("仅中文").tag("zh-Hans")
                    Text("仅英文").tag("en-US")
                }
            }

            Section("转换引擎") {
                engineRow("系统框架", detail: "ImageIO · PDFKit · Vision · AVFoundation", ok: true)
                engineRow("LibreOffice", detail: ToolLocator.libreOffice?.path ?? "未安装（Office → PDF 不可用）",
                          ok: model.tools.hasLibreOffice)
                engineRow("ffmpeg", detail: ToolLocator.find("ffmpeg")?.path ?? "未安装（MP3/FLAC/WebM 不可用）",
                          ok: model.tools.hasFFmpeg)
                engineRow("ImageMagick", detail: ToolLocator.find("magick")?.path ?? "未安装（WebP/JPEG XL 不可用）",
                          ok: model.tools.hasMagick)
                engineRow("calibre", detail: ToolLocator.find("ebook-convert")?.path ?? "未安装（电子书不可用）",
                          ok: model.tools.hasEbookConvert)
            }

            Section {
                Text("CONV 1.0 · 所有转换都在本机完成")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 360, height: 460)
    }

    private func engineRow(_ name: String, detail: String, ok: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(ok ? .green : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
    }
}
