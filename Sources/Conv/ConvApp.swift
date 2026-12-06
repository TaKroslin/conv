import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var model: AppModel?

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            AppDelegate.model?.add(urls: urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// 转换进行中退出：用系统 alert 让用户决定，不静默丢弃任务
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = AppDelegate.model, model.isConverting else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "还有文件正在转换"
        alert.informativeText = "退出会取消剩余任务，已完成的文件会保留。"
        alert.addButton(withTitle: "取消转换并退出")
        alert.addButton(withTitle: "继续转换")
        if alert.runModal() == .alertFirstButtonReturn {
            model.cancel()
            return .terminateNow
        }
        return .terminateCancel
    }
}

struct ConvApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        // 原生窗口：标题栏、红绿灯、缩放全部由系统渲染（不做任何隐藏或自绘）
        Window("格式转换", id: "main") {
            ContentView()
                .environmentObject(model)
                .background(NativeWindowBridge())
        }
        .defaultSize(width: 760, height: 560)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("添加文件…") { model.chooseFiles() }
                    .keyboardShortcut("o", modifiers: .command)
                Divider()
                Button("清空队列…") { model.confirmingClear = true }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(model.items.isEmpty || model.isConverting)
            }

            CommandGroup(after: .pasteboard) {
                Button("全选") { model.selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
                Button("移除所选") { model.removeSelected() }
                    .keyboardShortcut(.delete, modifiers: [])
                    .disabled(model.selection.isEmpty || model.isConverting)
                Button("撤销队列操作") { model.undoQueueChange() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!model.canUndoQueueChange)
            }

            CommandGroup(after: .toolbar) {
                Button("显示/隐藏检查器") { model.toggleInspector() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(model.items.isEmpty)
                Button("快速查看") { model.quickLookSelection() }
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(model.items.isEmpty)
            }

            CommandGroup(after: .sidebar) {
                Button(model.completedCount > 0 ? "重新转换" : "开始转换") { model.startConversion() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(!model.canConvert)
                Button("取消转换") { model.cancel() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!model.isConverting)
            }
        }

        // 原生设置窗口（⌘,），替代原来的 popover
        Settings {
            SettingsView(model: model)
        }
    }
}

/// 不做外观改造，只做三件事：
/// 1) 关掉窗口状态恢复（避免上一版残留尺寸覆盖初始大小）
/// 2) 开发用截图 / 自检
/// 3) 不再触碰任何系统窗口控件（红绿灯、缩放入口保持系统默认）
struct NativeWindowBridge: NSViewRepresentable {
    final class Coordinator { var configured = false }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        configure(view: view, coordinator: context.coordinator, attempt: 0)
        return view
    }

    private func configure(view: NSView, coordinator: Coordinator, attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.05)) {
            guard let window = view.window else {
                if attempt < 60 {
                    configure(view: view, coordinator: coordinator, attempt: attempt + 1)
                }
                return
            }
            guard !coordinator.configured else { return }
            coordinator.configured = true

            window.isRestorable = false
            window.setFrameAutosaveName("")
            window.collectionBehavior.insert(.moveToActiveSpace)
            if window.frame.width < 400 || window.frame.height < 300 {
                window.setContentSize(NSSize(width: 760, height: 560))
                window.center()
            }

            // 验证用：可强制浅色/深色外观
            if let appearance = ProcessInfo.processInfo.environment["CONV_APPEARANCE"] {
                let resolved = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
                NSApp.appearance = resolved
                window.appearance = resolved
            }

            // 验证用：把窗口内容渲染成 PNG
            if let path = ProcessInfo.processInfo.environment["CONV_SNAPSHOT"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    if let content = window.contentView,
                       let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                        content.layoutSubtreeIfNeeded()
                        content.displayIfNeeded()
                        content.cacheDisplay(in: content.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?
                            .write(to: URL(fileURLWithPath: path))
                    }
                }
            }

            // 验证用：导出原生环境自检 JSON
            if let path = ProcessInfo.processInfo.environment["CONV_SELF_CHECK"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    SelfCheck.dump(window: window, to: path)
                }
            }
        }
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// 对照验收清单逐项自检：窗口控件、工具栏、外观、无障碍设置、玻璃 API 可用性
enum SelfCheck {
    static func dump(window: NSWindow, to path: String) {
        let workspace = NSWorkspace.shared
        let buttons: [String: String] = [
            "close": describe(window.standardWindowButton(.closeButton)),
            "miniaturize": describe(window.standardWindowButton(.miniaturizeButton)),
            "zoom": describe(window.standardWindowButton(.zoomButton)),
        ]
        let payload: [String: Any] = [
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "window": [
                "title": window.title,
                "styleMask": window.styleMask.rawValue,
                "isRestorable": window.isRestorable,
                "titlebarAppearsTransparent": window.titlebarAppearsTransparent,
                "titleVisibility": window.titleVisibility.rawValue,
                "frame": NSStringFromRect(window.frame),
                "appearance": window.effectiveAppearance.name.rawValue,
                "isResizable": window.styleMask.contains(.resizable),
                "contentMinSize": NSStringFromSize(window.contentMinSize),
                "contentMaxSize": NSStringFromSize(window.contentMaxSize),
            ],
            "menuBar": (NSApp.mainMenu?.items.map { $0.title } ?? []),
            "trafficLights": buttons,
            "toolbar": [
                "hasToolbar": window.toolbar != nil,
                "itemCount": window.toolbar?.items.count ?? 0,
                "itemIds": (window.toolbar?.items.map(\.itemIdentifier.rawValue) ?? []),
            ],
            "accessibility": [
                "reduceTransparency": workspace.accessibilityDisplayShouldReduceTransparency,
                "increaseContrast": workspace.accessibilityDisplayShouldIncreaseContrast,
                "reduceMotion": workspace.accessibilityDisplayShouldReduceMotion,
            ],
            "glassAPIs": glassAPIs(),
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }

    private static func describe(_ button: NSButton?) -> String {
        guard let button else { return "missing" }
        return "present hidden=\(button.isHidden) enabled=\(button.isEnabled) style=\(button.bezelStyle.rawValue)"
    }

    private static func glassAPIs() -> [String: Any] {
        var result: [String: Any] = [:]
        if #available(macOS 26.0, *) {
            result["swiftui.glassEffect"] = true
            result["swiftui.GlassEffectContainer"] = true
            result["appkit.NSGlassEffectView"] = true
            result["appkit.NSGlassEffectContainerView"] = true
        }
        if #available(macOS 27.0, *) {
            result["appkit.effectIsInteractive"] = true
        }
        return result
    }
}
