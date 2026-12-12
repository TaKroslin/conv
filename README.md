# Conv · 原生 macOS 格式转换器

一个小巧的单窗口 App：把文件拖进来 → 选目标格式 → 转换。全部在本机完成，不联网、无第三方依赖、二进制约 1.3 MB。要求 **macOS 27**。

![界面](docs/screenshot.png)

## 安装

从 [Releases](https://github.com/TaKroslin/conv/releases) 下载 `Conv-1.0.dmg`，打开后把 Conv 拖进 Applications。

DMG 是 ad-hoc 签名（没有 Apple 开发者证书），所以从网络下载后首次打开需要去掉隔离属性：

```bash
xattr -dr com.apple.quarantine /Applications/Conv.app
```

## 从源码构建

需要 Xcode 26+（用到 Icon Composer 的 `ictool`）与 macOS 27 SDK：

```bash
swift build
scripts/build.sh      # 组 .app + 用官方 ictool 渲染图标 + ad-hoc 签名
scripts/make-dmg.sh   # 产出 out/Conv-1.0.dmg
```

自检：

```bash
swift test            # 25 个单元测试（Swift Testing）
scripts/smoke.sh      # 15 条真实转换冒烟（需要本机装了对应引擎）
```

## 支持的转换

| 输入 | 可输出 | 引擎 |
|---|---|---|
| HEIC / JPEG / PNG / TIFF / BMP / GIF / AVIF / JPEG 2000 | 同上任意 + PDF | ImageIO（原生） |
| PDF | PNG / JPEG / TIFF（按 DPI 逐页）、TXT（文字层） | PDFKit + CoreGraphics |
| 多张图片 | 合并成一个 PDF（A4 内等比居中，每图一页） | ImageIO |
| 多份 PDF | 合并成一个 PDF | PDFKit |
| Markdown / TXT / HTML / RTF | PDF | CoreText 分页（自写 Markdown 渲染） |
| DOCX / XLSX / PPTX / DOC / XLS / PPT / ODT / ODS | PDF | LibreOffice headless |
| 图片 / PDF | TXT（OCR） | Vision `VNRecognizeTextRequest`，中文 + 英文 |
| **视频** mp4 / mov / mkv / webm / avi / m4v / ts | **m4a（抽音轨）** / mp4 / mov / m4v / mkv / webm / avi / ts | AVFoundation（原生）；mp3、flac、webm、mkv 等走 ffmpeg |
| **音频** m4a / mp3 / wav / aac / flac / ogg / opus / aiff | 同上任意 | m4a 走 AVFoundation，其余走 ffmpeg |
| WebP / JPEG XL / ICO / PSD | 任意图片格式 | ImageMagick（需本机安装） |
| EPUB / MOBI / AZW3 | 同上 | calibre `ebook-convert`（需本机安装） |

混合批次（比如一张图 + 一个 md）也能用：按源类型分组，各自走各自的路由，统一转到选定的目标格式。

**不做**：PDF → Office、音频转视频、云上传、目录递归。

> 「从视频里提音频」= 把视频拖进来、目标选 **M4A**，走的是 AVFoundation 的
> `AVAssetExportPresetAppleM4A`（自动丢掉视频轨）；想要 mp3 就选 MP3（ffmpeg）。

## 队列与快捷键

队列是这个应用的主体，按 macOS 习惯设计：

- **添加**：工具栏 `+`、⌘O、把文件拖到窗口任意位置（空队列或有队列时都可以）。
- **删除**：选中后按 Delete，或右键「从队列移除」，或用工具栏 `−`。
- **多选**：⌘ 点选、⇧ 范围选、⌘A 全选。
- **排序**：直接拖动行；队列顺序就是处理顺序（多图合并 PDF 的页序）。
- **撤销**：⌘Z 撤销添加/删除/排序/清空（最多 20 步）。
- **清空**：⇧⌘K，会弹出系统确认框。
- **结果**：保留在队列里，直到你主动清理；行内显示输出文件名，右键可「在访达中显示 / 打开输出文件 / 复制输出路径 / 重新转换」。

| 快捷键 | 动作 |
|---|---|
| ⌘O | 添加文件 |
| ⌘A | 全选 |
| Delete | 移除所选 |
| ⌘Z | 撤销队列操作 |
| ⌘R | 开始 / 重新转换 |
| ⌘. | 取消转换 |
| ⇧⌘K | 清空队列（带确认） |
| ⌥⌘I | 显示/隐藏检查器 |
| 空格 | 快速查看 |
| ⌘, | 设置 |

### Inspector 与 Quick Look

- **检查器**（⌥⌘I 或工具栏最右按钮）：选中文件后显示**真实元数据**——图片分辨率/DPI/色彩模型，
  PDF 页数与页面尺寸，视频时长/分辨率/帧率/编码，音频采样率/声道/码率；读不到的项不显示。
  输出完成后面板里直接有「显示 / 打开 / 复制路径」。
- **快速查看**（空格）：调系统 Quick Look 面板，预览当前选择或检查器里的文件。

### 输出位置

三种策略：**与源文件同目录**（默认）、**固定文件夹**、**每次询问**（每批问一次）。
重名默认生成 `名称 2.png`，不覆盖已有文件。目标格式、质量、DPI、OCR 语言、输出策略都会记住。

### 状态与目标格式

每个文件有明确状态：等待中 / 正在转换 / 已完成 / 失败 / 不支持 / 已取消，**图标 + 文字**同时表达，不依赖颜色。批次进度在底部（`正在转换 3 / 8`、`6 个成功，2 个失败`）。

**每个文件有自己的目标格式**，可以不同：

- 底部选择器选一个格式 → 点「应用到所选 / 应用到全部文件」写到文件上；多选（⌘/⇧）后按钮只作用于所选。
- 想单独改一个：右键该行 →「目标格式」直接选。
- 列表每行显示自己的 `源格式 → 目标格式`；转换时按目标格式分组，各自转换。
- 还没设格式或格式不支持的文件会在上方汇总提示，不会悄悄跳过。

## 支持的转换

| 输入 | 可输出 | 引擎 |
|---|---|---|
| HEIC / JPEG / PNG / TIFF / BMP / GIF / AVIF / JPEG 2000 | 同上任意 + PDF | ImageIO（原生） |
| PDF | PNG / JPEG / TIFF（按 DPI 逐页）、TXT（文字层） | PDFKit + CoreGraphics |
| 多张图片 | 合并成一个 PDF（A4 内等比居中，每图一页） | ImageIO |
| 多份 PDF | 合并成一个 PDF | PDFKit |
| Markdown / TXT / HTML / RTF | PDF | CoreText 分页（自写 Markdown 渲染） |
| DOCX / XLSX / PPTX / DOC / XLS / PPT / ODT / ODS | PDF | LibreOffice headless |
| 图片 / PDF | TXT（OCR） | Vision `VNRecognizeTextRequest`，中文 + 英文 |
| **视频** mp4 / mov / mkv / webm / avi / m4v / ts | **m4a（抽音轨）** / mp4 / mov / m4v / mkv / webm / avi / ts | AVFoundation（原生）；mp3、flac、webm、mkv 等走 ffmpeg |
| **音频** m4a / mp3 / wav / aac / flac / ogg / opus / aiff | 同上任意 | m4a 走 AVFoundation，其余走 ffmpeg |
| WebP / JPEG XL / ICO / PSD | 任意图片格式 | ImageMagick（需本机安装） |
| EPUB / MOBI / AZW3 | 同上 | calibre `ebook-convert`（需本机安装） |

混合批次（比如一张图 + 一个 md）也能用：按源类型分组，各自走各自的路由，统一转到选定的目标格式。

**不做**：PDF → Office、音频转视频、云上传、目录递归。

> 「从视频里提音频」= 把视频拖进来、目标选 **M4A**，走的是 AVFoundation 的
> `AVAssetExportPresetAppleM4A`（自动丢掉视频轨）；想要 mp3 就选 MP3（ffmpeg）。

## 快捷键

| 快捷键 | 动作 |
|---|---|
| ⌘O | 选择文件 |
| ⌘↩ | 开始转换 |
| ⌘K | 清空列表 |
| Esc | 取消当前批次（转换中） |

也可以直接把文件拖到 App 图标上，或在 Finder 里「打开方式 → Conv」。

## 原生实现（macOS 27）

这不是「看起来像 macOS」的界面，而是全部由系统渲染：

- **窗口**：SwiftUI `Window` 场景 → 真实 `NSWindow`。标题栏、红绿灯（关闭/最小化/缩放）、
  缩放边缘、激活与焦点全部由系统管理；代码里没有任何隐藏或自绘窗口控件。
  `SelfCheck` 运行时导出：三个按钮 `hidden=false enabled=true`，`styleMask` 含
  `titled|closable|miniaturizable|resizable`。
- **控件**：`List`（`.inset`）、`ContentUnavailableView`、`Picker`（menu / segmented）、
  `Slider`、`ProgressView`、`Button`（`.glassProminent` / `.glass` / `.borderless`）、
  `Form(.grouped)`、`Settings` 场景、`.toolbar` + `ToolbarItemGroup`、原生右键菜单、
  `.dropDestination`、`.alert`、`.commands` 菜单栏。
- **Liquid Glass（官方 API）**
  - SwiftUI：`GlassEffectContainer`、`glassEffect(.regular.interactive(), in:)`、
    `glassEffectID(_:in:)`、`GlassButtonStyle`（`.glass`）、`GlassProminentButtonStyle`（`.glassProminent`）。
  - AppKit：`NSGlassEffectContainerView` + `NSGlassEffectView`（`.regular`、`cornerRadius`、
    `tintColor`、macOS 27 的 `effectIsInteractive`）用于拖入覆盖层。
  - 没有用 `NSVisualEffectView`、手写模糊、渐变或半透明矩形去模拟玻璃。
- **配色**：零硬编码颜色。全部使用系统语义色（`.secondary`、`.labelColor`、`.bar`、
  系统强调色），因此自动适配浅色/深色、提高对比度与降低透明度。
- **字体**：系统字体；只有「PNG → PDF」这类技术信息用等宽，属于数据而非界面装饰。

### 应用图标（Icon Composer）

图标不是手绘位图，而是 Apple 官方的 **Icon Composer 文档**：`Resources/AppIcon.icon/`
（`icon.json` + `Assets/Artwork.png`，带 `glass`、`specular`、`translucency`、`shadow` 参数）。
构建时用 Xcode 里的官方 `ictool` 渲染 Liquid Glass 效果，再经 `sips`/`iconutil` 打包成 `.icns`：

```bash
scripts/make-icon.sh out/Conv.app/Contents/Resources/AppIcon.icns
```

要改图标就替换 `Assets/Artwork.png`，或直接用 Icon Composer 打开 `AppIcon.icon` 调整层与玻璃参数。

### 验收自检

```bash
# 原生窗口 / 红绿灯 / 工具栏 / 外观 / 无障碍 运行时快照
open -a out/Conv.app --env CONV_SELF_CHECK=/tmp/selfcheck.json
# 浅色/深色外观（强制到该 App，不改系统设置）
open -a out/Conv.app --env CONV_APPEARANCE=dark --env CONV_SNAPSHOT=/tmp/dark.png
```

> 说明：离屏 `cacheDisplay` 渲染不包含 WindowServer 合成的玻璃材质，深色离屏图也不可靠；
> 真实观感请直接看运行中的窗口。玻璃与窗口控件的验证以 `CONV_SELF_CHECK` 的输出 + 实机截图为准。

## 开发

```bash
swift build                 # debug
swift test                  # 23 个单元测试（Swift Testing）
scripts/build.sh            # release + 组 .app + 生成图标 + ad-hoc 签名
scripts/smoke.sh            # 无头跑遍每条转换路由
scripts/make-dmg.sh         # 出 DMG
```

### 无头模式

App 二进制同时是 CLI，供自动化与冒烟测试使用：

```bash
out/Conv.app/Contents/MacOS/Conv --convert a.heic --to jpeg
out/Conv.app/Contents/MacOS/Conv --convert a.pdf --to png --dpi 300
out/Conv.app/Contents/MacOS/Conv --targets a.png a.md
out/Conv.app/Contents/MacOS/Conv --list
```

### 环境限制

项目最初在只有 Command Line Tools 的机器上完成，后来装了 Xcode 27.2，`@State` 等宏已经可用
（但代码仍保持 `ObservableObject` 写法，不需要改）。下面是当时踩到的约束，换机器时注意：

- 没有 `SwiftUIMacros` 插件 → `@State` / `@Bindable` / `@Observable` 都编译不过。
  全项目用 `ObservableObject` + `@Published` + 手工 `Binding`。
- 没有 `XCTest` → 测试用 **Swift Testing**；它的宏插件在
  `plugins/testing/libTestingMacros.dylib`，`Package.swift` 里用 `-load-plugin-library` 显式加载。
- 图标仍用 `scripts/make-icon.swift` 现画 + `iconutil`（不依赖 Xcode 的 `.xcassets`）。
- SwiftUI 的 `Window` 场景会被窗口状态恢复干扰（尺寸被历史残值覆盖），
  `WindowConfigurator` 里做了：关闭 `isRestorable`、清空 autosave 名、显式 `setContentSize` + `center`。

### 目录

```
Sources/ConvCore/          纯逻辑（无 UI），可单测
  Format.swift             格式矩阵与路由
  Converter.swift          分组执行与进度
  ToolLocator.swift        外部引擎绝对路径探测
  Engines/                 ImageIO / PDF / TextPDF / Vision OCR / Office / CLI
Sources/Conv/              SwiftUI 界面 + 无头 CLI 入口
Tests/ConvCoreTests/       18 个测试
scripts/                   图标 / 打包 / 冒烟测试
```

## 已修复的关键缺陷

- **媒体文件目标列表为空**：`Converter.targets` 里有一份**重复的格式排序表**（没有音视频），
  把候选格式全部过滤掉了；命令行走的是 `CapabilityMatrix` 里的那份，所以只有 GUI 坏。
  现已收敛为单一数据源 `CapabilityMatrix.targetOrder`，并加了回归测试。
- **队列不能追加 / 不好删除**：改为工具栏 `+`/`−`、多选、Delete、右键菜单、拖拽排序、⌘Z 撤销。
- **转换结果会被覆盖/丢失**：改造为显式 `JobStatus`，逐文件回调更新，取消时保留已完成结果。

## 排障

| 现象 | 处理 |
|---|---|
| 拖进文件但格式菜单是空的 | 该类型组合没有可用路由（例如 PDF 只转 PDF） |
| Office → PDF 灰掉 | 没检测到 LibreOffice；`/Applications/LibreOffice.app` 或 PATH 里的 `soffice` |
| WebP / 电子书选项不出现 | 需要 `magick` / `ebook-convert`，装好后重启 App |
| PDF 转 TXT 报「没有文字层」 | 该 PDF 是扫描件，请选 TXT 走 OCR |
| 首次访问桌面/文稿弹权限 | 系统 TCC 限制，拖放或 `⌘O` 选择后即授权 |
