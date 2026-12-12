import SwiftUI
import AppKit
import ConvCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Namespace private var glassNamespace

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )
    }

    var body: some View {
        Group {
            if model.items.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    FileListView()
                    Divider()
                    ControlBar(namespace: glassNamespace)
                }
            }
        }
        .frame(minWidth: 320, minHeight: 420)
        .inspector(isPresented: $model.showingInspector) {
            InspectorView()
                .environmentObject(model)
                .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.chooseFiles()
                } label: {
                    Label("添加文件", systemImage: "plus")
                }
                .keyboardShortcut("o", modifiers: .command)
                .help("添加文件（⌘O）")

                Button {
                    model.removeSelected()
                } label: {
                    Label("移除所选", systemImage: "minus")
                }
                .disabled(model.selection.isEmpty || model.isConverting)
                .help("移除所选（Delete）")

                Button {
                    model.toggleInspector()
                } label: {
                    Label("检查器", systemImage: "sidebar.right")
                }
                .help("显示/隐藏检查器（⌥⌘I）")

                SettingsLink {
                    Label("设置", systemImage: "gearshape")
                }
                .help("设置（⌘,）")
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls: urls)
            return !urls.isEmpty
        } isTargeted: { targeted in
            model.isDropTargeted = targeted
        }
        .overlay {
            if model.isDropTargeted {
                GlassDropOverlay()
                    .padding(40)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .alert("操作未完成", isPresented: errorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
        .confirmationDialog("清空整个队列？", isPresented: $model.confirmingClear) {
            Button("清空队列", role: .destructive) { model.clearAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("已完成的转换结果会从队列中移除，输出文件仍保留在磁盘上。")
        }
        .onAppear {
            AppDelegate.model = model
            let env = ProcessInfo.processInfo.environment
            if let raw = env["CONV_SNAPSHOT_FILES"], !raw.isEmpty {
                model.add(urls: raw.split(separator: ":").map { URL(fileURLWithPath: String($0)) })
            }
            if env["CONV_SHOW_INSPECTOR"] != nil {
                model.showingInspector = true
                if let first = model.items.first { model.selection = [first.id] }
            }
            if env["CONV_TOGGLE_TEST"] != nil {
                var widths: [String: Double] = [:]
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    widths["before"] = model.windowWidth
                    model.toggleInspector()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        widths["open"] = model.windowWidth
                        model.toggleInspector()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            widths["closed"] = model.windowWidth
                            if let path = env["CONV_TOGGLE_OUT"],
                               let data = try? JSONSerialization.data(withJSONObject: widths, options: [.prettyPrinted]) {
                                try? data.write(to: URL(fileURLWithPath: path))
                            }
                        }
                    }
                }
            }
            if env["CONV_AUTORUN"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    if let name = env["CONV_AUTORUN_TARGET"],
                       let target = Format.from(extension: name) {
                        model.draftTarget = target
                        model.applyDraftTarget()
                    }
                    // 可选：逐文件覆盖格式 "path=ext,path=ext"
                    if let perFile = env["CONV_AUTORUN_PERFILE"] {
                        for pair in perFile.split(separator: ",") {
                            let parts = pair.split(separator: "=")
                            guard parts.count == 2, let fmt = Format.from(extension: String(parts[1])) else { continue }
                            let url = URL(fileURLWithPath: String(parts[0]))
                            if let item = model.items.first(where: { $0.source == url }) {
                                model.setTarget(fmt, for: item.id)
                            }
                        }
                    }
                    model.startConversion()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
                    let report: [String: Any] = [
                        "draftTarget": model.draftTarget?.rawValue ?? "nil",
                        "targets": model.availableTargets.map { $0.rawValue },
                        "perItemTargets": model.items.map { [$0.source.lastPathComponent, $0.target?.rawValue ?? "nil"] },
                        "items": model.items.count,
                        "statuses": model.items.map { [$0.source.lastPathComponent, $0.status.label] },
                        "outputs": model.items.flatMap { $0.outputs.map { $0.path } },
                        "error": model.lastError ?? "",
                        "isConverting": model.isConverting,
                    ]
                    if let path = env["CONV_AUTORUN_OUT"] {
                        let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted])
                        try? data?.write(to: URL(fileURLWithPath: path))
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("拖入文件开始", systemImage: "doc.badge.plus")
        } description: {
            Text("图片 · PDF · 文档 · 音视频")
        } actions: {
            Button("选择文件…") {
                model.chooseFiles()
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls: urls)
            return !urls.isEmpty
        } isTargeted: { targeted in
            model.isDropTargeted = targeted
        }
    }
}
