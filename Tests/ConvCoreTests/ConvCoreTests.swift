import Testing
import Foundation
@testable import ConvCore

@Suite("格式识别")
struct FormatTests {

    @Test("扩展名别名")
    func extensionAliases() {
        #expect(Format.from(extension: "jpg") == .jpeg)
        #expect(Format.from(extension: "JPG") == .jpeg)
        #expect(Format.from(extension: "htm") == .html)
        #expect(Format.from(extension: "md") == .md)
        #expect(Format.from(extension: "xyz") == nil)
    }

    @Test("URL 判定")
    func urlDetection() {
        #expect(Format.from(url: URL(fileURLWithPath: "/tmp/a/shot.HEIC")) == .heic)
        #expect(Format.from(url: URL(fileURLWithPath: "/tmp/a.docx")) == .docx)
    }

    @Test("有损格式分类")
    func lossyClassification() {
        #expect(ImageIOEngine.isLossy(.jpeg))
        #expect(ImageIOEngine.isLossy(.heic))
        #expect(!ImageIOEngine.isLossy(.png))
        #expect(!ImageIOEngine.isLossy(.pdf))
    }
}

@Suite("能力矩阵")
struct MatrixTests {

    let matrix = CapabilityMatrix()
    let noCLI = ToolAvailability(hasMagick: false, hasEbookConvert: false, hasLibreOffice: false)
    let fullCLI = ToolAvailability(hasMagick: true, hasEbookConvert: true, hasLibreOffice: true)

    @Test("图像互转")
    func imageToImage() {
        #expect(matrix.route(from: [.png], to: .jpeg, tools: noCLI) != nil)
        #expect(matrix.route(from: [.heic], to: .png, tools: noCLI) != nil)
    }

    @Test("多图合成 PDF")
    func imagesToPDF() {
        #expect(matrix.route(from: [.png, .jpeg], to: .pdf, tools: noCLI) != nil)
    }

    @Test("单个 PDF 不能转 PDF，多份可以合并")
    func pdfMerge() {
        #expect(matrix.route(from: [.pdf], to: .pdf, tools: noCLI) == nil)
        #expect(matrix.route(from: [.pdf, .pdf], to: .pdf, tools: noCLI) != nil)
    }

    @Test("PDF 转图与转文本")
    func pdfToOthers() {
        #expect(matrix.route(from: [.pdf], to: .png, tools: noCLI) != nil)
        #expect(matrix.route(from: [.pdf], to: .txt, tools: noCLI) != nil)
    }

    @Test("文本转 PDF，文本转文本无意义")
    func textRoutes() {
        #expect(matrix.route(from: [.md], to: .pdf, tools: noCLI) != nil)
        #expect(matrix.route(from: [.txt], to: .pdf, tools: noCLI) != nil)
        #expect(matrix.route(from: [.txt], to: .txt, tools: noCLI) == nil)
    }

    @Test("Office 需要 LibreOffice")
    func officeNeedsLibreOffice() {
        #expect(matrix.route(from: [.docx], to: .pdf, tools: noCLI) == nil)
        #expect(matrix.route(from: [.docx], to: .pdf, tools: fullCLI) != nil)
    }

    @Test("WebP 需要 ImageMagick")
    func webpNeedsMagick() {
        #expect(matrix.route(from: [.png], to: .webp, tools: noCLI) == nil)
        #expect(matrix.route(from: [.png], to: .webp, tools: fullCLI) != nil)
    }

    @Test("电子书需要 calibre")
    func ebookNeedsCalibre() {
        #expect(matrix.route(from: [.epub], to: .mobi, tools: noCLI) == nil)
        #expect(matrix.route(from: [.epub], to: .mobi, tools: fullCLI) != nil)
    }

    @Test("目标格式列表以 PDF 打头")
    func targetsOrder() {
        let targets = matrix.targets(for: [.png], tools: noCLI)
        #expect(targets.first == .pdf)
        #expect(targets.contains(.jpeg))
    }

    @Test("图片转文本走 OCR")
    func ocrRoute() {
        #expect(matrix.route(from: [.png], to: .txt, tools: noCLI) == .visionOCR)
    }
}

@Suite("音视频路由")
struct MediaMatrixTests {

    let matrix = CapabilityMatrix()
    let native = ToolAvailability(hasFFmpeg: true)
    let noTools = ToolAvailability()

    @Test("视频抽音轨走 AVFoundation（m4a）")
    func extractAudio() {
        #expect(matrix.route(from: [.mp4], to: .m4a, tools: noTools) == .media)
        #expect(matrix.route(from: [.mov], to: .m4a, tools: noTools) == .media)
    }

    @Test("视频转 mp4/mov 走原生")
    func nativeVideo() {
        #expect(matrix.route(from: [.mkv], to: .mp4, tools: noTools) == .media)
        #expect(matrix.route(from: [.mp4], to: .mov, tools: noTools) == .media)
    }

    @Test("mp3/flac/webm 需要 ffmpeg")
    func ffmpegFormats() {
        #expect(matrix.route(from: [.mp4], to: .mp3, tools: noTools) == nil)
        #expect(matrix.route(from: [.mp4], to: .mp3, tools: native) == .ffmpeg)
        #expect(matrix.route(from: [.mp4], to: .mkv, tools: native) == .ffmpeg)
        #expect(matrix.route(from: [.m4a], to: .flac, tools: native) == .ffmpeg)
    }

    @Test("音频不能转成视频")
    func audioToVideoUnsupported() {
        #expect(matrix.route(from: [.mp3], to: .mp4, tools: native) == nil)
    }

    @Test("目标菜单包含音视频格式")
    func mediaInTargets() {
        let videoTargets = matrix.targets(for: [.mp4], tools: native)
        #expect(videoTargets.contains(.m4a))
        #expect(videoTargets.contains(.mp3))
        #expect(videoTargets.contains(.mp4) == false, "同格式不展示")
    }
}

@Suite("目标格式列表")
struct TargetListTests {

    @Test("媒体文件的目标列表不为空（回归：曾因排序表过期被全部过滤）")
    func mediaTargetsNotFiltered() {
        let converter = Converter(tools: ToolAvailability(hasFFmpeg: true))
        let targets = converter.targets(for: [URL(fileURLWithPath: "/tmp/a.mp4")])
        #expect(targets.contains(.mp3))
        #expect(targets.contains(.m4a))
        #expect(targets.contains(.mov))
        #expect(!targets.contains(.mp4), "同格式不应出现在目标里")
    }

    @Test("单选目标与批量并集一致")
    func perFileTargetsConsistent() {
        let converter = Converter(tools: ToolAvailability(hasFFmpeg: true))
        let single = converter.targets(forSingle: URL(fileURLWithPath: "/tmp/a.mp3"))
        #expect(single.contains(.m4a))
        #expect(single.contains(.wav))
        #expect(!single.contains(.mp3))
    }
}

@Suite("输出命名")
struct NamingTests {

    @Test("同名冲突自动加序号")
    func collision() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("conv-naming-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("photo.heic")
        try Data("x".utf8).write(to: source)

        let first = OutputNaming.uniqueDestination(for: source, target: .jpeg, directory: dir)
        #expect(first.lastPathComponent == "photo.jpeg")
        try Data("x".utf8).write(to: first)

        let second = OutputNaming.uniqueDestination(for: source, target: .jpeg, directory: dir)
        #expect(second.lastPathComponent == "photo 2.jpeg")
    }

    @Test("分页输出同批避让")
    func pageCollision() {
        var existing = Set<String>()
        let dir = URL(fileURLWithPath: "/tmp")
        let first = OutputNaming.uniqueDestination(stem: "book", target: .png, directory: dir, existing: &existing)
        let second = OutputNaming.uniqueDestination(stem: "book", target: .png, directory: dir, existing: &existing)
        #expect(first.path != second.path)
    }
}

@Suite("Markdown 渲染")
struct MarkdownRenderTests {

    @Test("标题识别")
    func headingDetection() {
        #expect(TextPDFEngine.headingLevel("# 标题") == 1)
        #expect(TextPDFEngine.headingLevel("### 三级") == 3)
        #expect(TextPDFEngine.headingLevel("#没有空格") == nil)
        #expect(TextPDFEngine.headingLevel("正文") == nil)
    }

    @Test("粗体标记被吃掉、列表变项目符号")
    func inlineAndList() {
        let attributed = TextPDFEngine.renderMarkdown("# 标题\n\n正文 **粗体** 结尾\n\n- 列表项\n")
        #expect(attributed.length > 0)
        let text = attributed.string
        #expect(text.contains("标题"))
        #expect(text.contains("粗体"))
        #expect(text.contains("• 列表项"))
        #expect(!text.contains("**"))
    }

    @Test("代码块保留内容去掉围栏")
    func codeFence() {
        let attributed = TextPDFEngine.renderMarkdown("```\nlet x = 1\n```\n")
        #expect(attributed.string.contains("let x = 1"))
        #expect(!attributed.string.contains("```"))
    }
}
