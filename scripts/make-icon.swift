#!/usr/bin/env swift
// 生成 AppIcon.iconset（深绿底 + 浅绿对调箭头），随后由 build.sh 用 iconutil 转 icns
import AppKit
import Foundation

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
let outputDir = URL(fileURLWithPath: outputPath, isDirectory: true)
try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func drawIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    let size = CGFloat(pixelSize)
    let inset = size * 0.035
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = size * 0.225

    let body = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGradient(colors: [NSColor(hex: 0x235D3C), NSColor(hex: 0x0E1813)])?.draw(in: body, angle: -90)

    // 顶部一层极淡高光，避免整块死平
    let highlight = NSBezierPath(
        roundedRect: rect.insetBy(dx: size * 0.04, dy: size * 0.04),
        xRadius: radius * 0.82,
        yRadius: radius * 0.82
    )
    NSColor(hex: 0x7CC09B).withAlphaComponent(0.05).setFill()
    highlight.fill()

    NSColor(hex: 0x7CC09B).withAlphaComponent(0.22).setStroke()
    body.lineWidth = max(1, size * 0.012)
    body.stroke()

    // 对调箭头：用 SF Symbol arrow.left.arrow.right 更可靠
    let symbolPointSize = size * 0.42
    let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
    if let symbol = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        symbol.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        NSColor(hex: 0x7CC09B).set()
        NSRect(origin: .zero, size: symbol.size).fill(using: .sourceAtop)
        tinted.unlockFocus()

        let target = CGRect(
            x: (size - symbol.size.width) / 2,
            y: (size - symbol.size.height) / 2,
            width: symbol.size.width,
            height: symbol.size.height
        )
        tinted.draw(in: target)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

struct IconSlot {
    let filename: String
    let pixels: Int
}

let slots: [IconSlot] = [
    IconSlot(filename: "icon_16x16.png", pixels: 16),
    IconSlot(filename: "icon_16x16@2x.png", pixels: 32),
    IconSlot(filename: "icon_32x32.png", pixels: 32),
    IconSlot(filename: "icon_32x32@2x.png", pixels: 64),
    IconSlot(filename: "icon_128x128.png", pixels: 128),
    IconSlot(filename: "icon_128x128@2x.png", pixels: 256),
    IconSlot(filename: "icon_256x256.png", pixels: 256),
    IconSlot(filename: "icon_256x256@2x.png", pixels: 512),
    IconSlot(filename: "icon_512x512.png", pixels: 512),
    IconSlot(filename: "icon_512x512@2x.png", pixels: 1024),
]

var written = 0
for slot in slots {
    guard let data = drawIcon(pixelSize: slot.pixels) else {
        FileHandle.standardError.write(Data("图标渲染失败：\(slot.filename)\n".utf8))
        continue
    }
    let url = outputDir.appendingPathComponent(slot.filename)
    do {
        try data.write(to: url)
        written += 1
    } catch {
        FileHandle.standardError.write(Data("写入失败：\(slot.filename)\n".utf8))
    }
}
print("已生成 \(written) 张图标 → \(outputDir.path)")
