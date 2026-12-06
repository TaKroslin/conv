import Foundation
import AppKit

/// 文字类文档 → PDF。自己写的极简 Markdown 渲染，保持全站等宽字体观感。
public enum TextPDFEngine {

    // MARK: 字体

    static let bodySize: CGFloat = 11
    static let codeSize: CGFloat = 10

    static var bodyFont: NSFont { .monospacedSystemFont(ofSize: bodySize, weight: .regular) }
    static var boldFont: NSFont { .monospacedSystemFont(ofSize: bodySize, weight: .semibold) }
    static var codeFont: NSFont { .monospacedSystemFont(ofSize: codeSize, weight: .regular) }

    static var textColor: NSColor { NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.10, alpha: 1) }
    static var secondaryColor: NSColor { NSColor(calibratedWhite: 0.38, alpha: 1) }
    static var codeBackground: NSColor { NSColor(calibratedWhite: 0.94, alpha: 1) }

    // MARK: 入口

    public static func convert(_ source: URL, to target: Format, destination: URL) throws {
        guard target == .pdf else {
            throw ConversionError.unsupported("文字文档只能转 PDF")
        }
        let attributed = try attributedString(from: source)
        try PDFEngine.renderAttributedToPDF(attributed, destination: destination)
    }

    public static func attributedString(from source: URL) throws -> NSAttributedString {
        let format = Format.from(url: source)
        switch format {
        case .md:
            let text = try String(contentsOf: source, encoding: .utf8)
            return renderMarkdown(text)
        case .html:
            let data = try Data(contentsOf: source)
            let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue,
            ]
            if let attr = try? NSAttributedString(data: data, options: options, documentAttributes: nil),
               attr.length > 0 {
                return restyle(attr)
            }
            let fallback = String(data: data, encoding: .utf8) ?? ""
            return plain(fallback)
        case .rtf:
            let data = try Data(contentsOf: source)
            if let attr = try? NSAttributedString(rtf: data, documentAttributes: nil) {
                return restyle(attr)
            }
            return plain(String(data: data, encoding: .utf8) ?? "")
        default:
            let text: String
            do {
                text = try String(contentsOf: source, encoding: .utf8)
            } catch {
                text = (try? String(contentsOf: source, encoding: .isoLatin1)) ?? ""
            }
            return plain(text)
        }
    }

    // MARK: 纯文本

    static func plain(_ text: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        return NSAttributedString(string: text, attributes: [
            .font: bodyFont,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph,
        ])
    }

    /// HTML/RTF 解析出来的内容强制换成等宽字体与深色，避免自带 CSS 配色压不住
    static func restyle(_ attr: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: attr)
        let range = NSRange(location: 0, length: result.length)
        result.addAttributes([
            .foregroundColor: textColor,
        ], range: range)
        result.enumerateAttribute(.font, in: range) { value, subRange, _ in
            guard let font = value as? NSFont else { return }
            let size = min(max(font.pointSize, 9), 22)
            let weight: NSFont.Weight = font.fontDescriptor.symbolicTraits.contains(.bold) ? .semibold : .regular
            result.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size, weight: weight), range: subRange)
        }
        return result
    }

    // MARK: Markdown

    static func renderMarkdown(_ text: String) -> NSAttributedString {
        let output = NSMutableAttributedString()
        var inCodeBlock = false
        var codeBuffer: [String] = []

        func flushCode() {
            guard !inCodeBlock, !codeBuffer.isEmpty else { return }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 2
            paragraph.firstLineHeadIndent = 10
            paragraph.headIndent = 10
            paragraph.paragraphSpacing = 10
            let body = codeBuffer.joined(separator: "\n")
            output.append(NSAttributedString(string: body + "\n", attributes: [
                .font: codeFont,
                .foregroundColor: textColor,
                .backgroundColor: codeBackground,
                .paragraphStyle: paragraph,
            ]))
            codeBuffer.removeAll()
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if inCodeBlock {
                    inCodeBlock = false
                    flushCode()
                } else {
                    inCodeBlock = true
                }
                continue
            }
            if inCodeBlock {
                codeBuffer.append(line)
                continue
            }

            if trimmed.isEmpty {
                output.append(NSAttributedString(string: "\n"))
                continue
            }

            // 标题
            if let heading = headingLevel(trimmed) {
                let sizes: [CGFloat] = [20, 17, 15, 13, 12, 11.5]
                let size = sizes[min(heading - 1, sizes.count - 1)]
                let paragraph = NSMutableParagraphStyle()
                paragraph.paragraphSpacingBefore = heading == 1 ? 6 : 12
                paragraph.paragraphSpacing = 6
                let content = String(trimmed.dropFirst(heading)).trimmingCharacters(in: .whitespaces)
                output.append(inline(content, baseSize: size, bold: true, color: textColor, paragraph: paragraph))
                continue
            }

            // 分隔线
            if trimmed == "---" || trimmed == "***" {
                output.append(NSAttributedString(string: "\n" + String(repeating: "─", count: 46) + "\n\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .regular),
                    .foregroundColor: secondaryColor,
                ]))
                continue
            }

            // 引用
            if trimmed.hasPrefix("> ") {
                let paragraph = NSMutableParagraphStyle()
                paragraph.firstLineHeadIndent = 14
                paragraph.headIndent = 14
                paragraph.lineSpacing = 3
                let content = String(trimmed.dropFirst(2))
                output.append(inline("▏ " + content, baseSize: bodySize, bold: false, color: secondaryColor, paragraph: paragraph))
                continue
            }

            // 列表
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                let paragraph = NSMutableParagraphStyle()
                paragraph.firstLineHeadIndent = 12
                paragraph.headIndent = 12
                paragraph.lineSpacing = 3
                let content = String(trimmed.dropFirst(2))
                output.append(inline("• " + content, baseSize: bodySize, bold: false, color: textColor, paragraph: paragraph))
                continue
            }

            // 正文
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            paragraph.paragraphSpacing = 4
            output.append(inline(trimmed, baseSize: bodySize, bold: false, color: textColor, paragraph: paragraph))
        }

        if inCodeBlock { flushCode() }
        if output.length == 0 {
            return plain(text)
        }
        return output
    }

    static func headingLevel(_ line: String) -> Int? {
        var count = 0
        for char in line {
            if char == "#" { count += 1 } else { break }
        }
        guard count >= 1, count <= 6 else { return nil }
        let rest = line.dropFirst(count)
        guard rest.hasPrefix(" ") else { return nil }
        return count
    }

    /// 行内语法：**粗体**、`代码`、*斜体*、[链接](url)
    static func inline(
        _ text: String,
        baseSize: CGFloat,
        bold: Bool,
        color: NSColor,
        paragraph: NSParagraphStyle
    ) -> NSAttributedString {
        let baseFont = NSFont.monospacedSystemFont(ofSize: baseSize, weight: bold ? .semibold : .regular)
        let result = NSMutableAttributedString()
        var index = text.startIndex

        func append(_ string: String, font: NSFont, bg: NSColor? = nil, fg: NSColor = color) {
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: fg,
                .paragraphStyle: paragraph,
            ]
            if let bg { attrs[.backgroundColor] = bg }
            result.append(NSAttributedString(string: string, attributes: attrs))
        }

        while index < text.endIndex {
            let rest = text[index...]

            if rest.hasPrefix("**"), let close = rest.dropFirst(2).range(of: "**") {
                let inner = String(rest.dropFirst(2)[..<close.lowerBound])
                append(inner, font: NSFont.monospacedSystemFont(ofSize: baseSize, weight: .bold))
                index = close.upperBound
                continue
            }
            if rest.hasPrefix("`"), let close = rest.dropFirst().firstIndex(of: "`") {
                let inner = String(rest.dropFirst()[..<close])
                append(inner, font: NSFont.monospacedSystemFont(ofSize: baseSize - 1, weight: .regular), bg: codeBackground)
                index = text.index(after: close)
                continue
            }
            if rest.hasPrefix("*"), let close = rest.dropFirst().firstIndex(of: "*") {
                let inner = String(rest.dropFirst()[..<close])
                append(inner, font: NSFont.monospacedSystemFont(ofSize: baseSize, weight: .regular))
                index = text.index(after: close)
                continue
            }
            if rest.hasPrefix("["), let closeBracket = rest.firstIndex(of: "]"),
               let openParen = rest.index(closeBracket, offsetBy: 0) as String.Index?,
               rest.index(after: closeBracket) < rest.endIndex,
               rest[rest.index(after: closeBracket)] == "(",
               let closeParen = rest.firstIndex(of: ")") {
                _ = openParen
                let label = String(rest[rest.index(after: rest.startIndex)..<closeBracket])
                let url = String(rest[rest.index(closeBracket, offsetBy: 2)..<closeParen])
                append(label, font: baseFont)
                append(" (\(url))", font: NSFont.monospacedSystemFont(ofSize: baseSize - 1, weight: .regular), fg: secondaryColor)
                index = rest.index(after: closeParen)
                continue
            }

            append(String(text[index]), font: baseFont)
            index = text.index(after: index)
        }

        result.append(NSAttributedString(string: "\n", attributes: [
            .font: baseFont,
            .paragraphStyle: paragraph,
        ]))
        return result
    }
}
