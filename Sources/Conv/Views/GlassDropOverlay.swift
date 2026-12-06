import SwiftUI
import AppKit

/// 官方 AppKit 玻璃覆盖层：拖入文件时的提示。
/// 用 NSGlassEffectContainerView + NSGlassEffectView（不是 NSVisualEffectView），
/// 并开启 macOS 27 的 effectIsInteractive。
struct GlassDropOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectContainerView {
        let container = NSGlassEffectContainerView()
        container.spacing = 8

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = 18
        glass.tintColor = .controlAccentColor
        if #available(macOS 27.0, *) {
            glass.effectIsInteractive = true
        }
        glass.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: "松开即可添加")
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView(image: NSImage(systemSymbolName: "arrow.down.doc.fill",
                                              accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .controlAccentColor
        icon.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let host = NSView()
        host.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: host.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: host.trailingAnchor, constant: -20),
            host.widthAnchor.constraint(greaterThanOrEqualToConstant: 240),
            host.heightAnchor.constraint(equalToConstant: 92),
        ])

        glass.contentView = host
        container.contentView = glass
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    func updateNSView(_ nsView: NSGlassEffectContainerView, context: Context) {}
}
