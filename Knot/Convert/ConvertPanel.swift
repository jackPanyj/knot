import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import QuickLookThumbnailing

/// 转换窗口的数据：拖进来的文件、选项、每个文件的进度
@MainActor
final class ConvertModel: ObservableObject {
    struct Item: Identifiable, Equatable {
        /// skipped：压缩省不下空间，没留结果（不算失败）
        enum State: Equatable { case waiting, working, done, skipped(String), failed(String) }
        let id = UUID()
        let url: URL
        let kind: MediaConverter.Kind
        let size: Int64?
        var state: State = .waiting
        var output: URL?
        var outputSize: Int64?
        /// 转好后显示的说明，比如「共 42 句字幕」；没有就显示体积变化
        var note: String?
        /// 正在做哪一步，比如「识别中 43%」
        var progress: String?
    }

    @Published private(set) var items: [Item] = []
    /// 上次拖进来但不支持的文件数
    @Published private(set) var skipped = 0
    @Published private(set) var running = false
    @Published var imageFormat: MediaConverter.ImageFormat? = .jpeg
    @Published var quality = 0.8
    @Published var maxEdge: Int?
    @Published var videoTarget: MediaConverter.VideoTarget = .compress
    @Published var gif = MediaConverter.GIFOptions.standard
    /// 测试用：压缩至少要省下的比例
    var minimumSaving = MediaConverter.defaultMinimumSaving
    @Published var subtitles = Subtitles.Options.standard()
    /// 这台电脑能不能用系统的 AI 模型：能用才显示开关
    @Published var aiAvailable = SubtitleAI.isAvailable
    /// 要译文、但系统翻译的语言包还没下载：窗口上给下载按钮
    @Published private(set) var needsLanguagePack = false
    typealias SubtitleRun = @Sendable (URL, Subtitles.Options, @escaping @Sendable (Subtitles.Step) -> Void) async throws -> (url: URL, count: Int)
    /// 测试时换掉，不真的跑识别
    var makeSubtitles: SubtitleRun = { url, options, progress in
        guard #available(macOS 26, *) else { throw Subtitles.Failure.needsNewerSystem }
        return try await SubtitleMaker.make(url, options: options, progress: progress)
    }

    static let edges = [3840, 2560, 1920, 1280, 800]

    var hasImages: Bool { items.contains { $0.kind == .image } }
    var hasVideos: Bool { items.contains { $0.kind == .video } }
    var outputs: [URL] { items.compactMap { $0.state == .done ? $0.output : nil } }
    var pending: Bool { items.contains { $0.state == .waiting } }
    /// 已经处理完的（成功、没变小、失败都算）
    var finished: Int { items.filter { if case .waiting = $0.state { false } else if case .working = $0.state { false } else { true } }.count }
    var savedBytes: Int64 { Self.saved(items.filter { $0.state == .done }.map { ($0.size ?? 0, $0.outputSize) }) }

    static func saved(_ pairs: [(Int64, Int64?)]) -> Int64 {
        pairs.reduce(0) { sum, p in sum + max(0, p.0 - (p.1 ?? p.0)) }
    }

    func add(_ urls: [URL]) {
        var skip = 0
        for url in urls {
            guard let kind = MediaConverter.kind(of: url) else { skip += 1; continue }
            if items.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            items.append(Item(url: url, kind: kind, size: size))
        }
        skipped = skip
    }

    /// 「选择文件…」从哪开始：已有文件所在的文件夹 → 上次选的文件夹 → 下载
    func startDirectory(last: URL?, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        items.first?.url.deletingLastPathComponent() ?? last ?? home.appendingPathComponent("Downloads")
    }

    func remove(_ id: Item.ID) { items.removeAll { $0.id == id && $0.state != .working } }

    func clear() {
        guard !running else { return }
        items = []
        skipped = 0
    }

    /// 改列表里的一条；已经被移出去了返回 false
    @discardableResult
    private func update(_ id: Item.ID, _ change: (inout Item) -> Void) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
        change(&items[i])
        return true
    }

    /// 弹系统的下载窗口，下好后自动重做
    func downloadLanguagePack() {
        guard #available(macOS 15, *) else { return }
        let d = subtitles.direction
        LanguagePackWindow.present(source: d.source, target: d.target) { [weak self] in Task { await self?.run() } }
    }

    /// 依次转换还没转过的文件；转过的再点一次「开始」会按新选项重转
    func run() async {
        guard !running else { return }
        running = true
        defer { running = false }
        if !pending { for i in items.indices { items[i].state = .waiting; items[i].output = nil; items[i].outputSize = nil; items[i].note = nil } }
        let image = MediaConverter.ImageOptions(format: imageFormat, quality: quality, maxEdge: maxEdge)
        let target = videoTarget, gif = gif, saving = minimumSaving, makeSubtitles = makeSubtitles
        var subtitles = subtitles
        subtitles.ai = subtitles.ai && aiAvailable
        let subtitleOptions = subtitles
        needsLanguagePack = false
        // 按 id 找，不按下标：转换中可以把还在排队的移出列表
        for item in items where item.state == .waiting {
            guard update(item.id, { $0.state = .working; $0.progress = nil }) else { continue }
            do {
                if item.kind == .video, target == .subtitles {
                    let id = item.id
                    let r = try await makeSubtitles(item.url, subtitleOptions) { step in
                        Task { @MainActor [weak self] in self?.update(id) { if $0.state == .working { $0.progress = step.text } } }
                    }
                    update(id) { $0.output = r.url; $0.note = String(localized: "共 \(r.count) 句字幕"); $0.state = .done }
                    continue
                }
                let out: URL
                switch item.kind {
                case .image: out = try await Task.detached { try MediaConverter.convertImage(item.url, options: image) }.value
                case .video: out = try await MediaConverter.convertVideo(item.url, target: target, gif: gif, minimumSaving: saving)
                }
                update(item.id) {
                    $0.output = out
                    $0.outputSize = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                    $0.state = .done
                }
            } catch MediaConverter.ConvertError.notSmaller {
                update(item.id) { $0.state = .skipped(MediaConverter.ConvertError.notSmaller.localizedDescription) }
            } catch TranslationError.languagePackNotInstalled {
                needsLanguagePack = true
                update(item.id) { $0.state = .failed(String(localized: "要先下载翻译语言包")) }
            } catch {
                if target == .subtitles { knotLog("subtitles failed: \(error.localizedDescription)", level: "warn") }
                update(item.id) { $0.state = .failed(error.localizedDescription) }
            }
        }
        knotLog("convert: \(outputs.count)/\(items.count) done")
    }
}

/// 格式转换窗口：拖文件进来，或打开时带上访达里选中的文件
@MainActor
final class ConvertPanel {
    static let shared = ConvertPanel()
    let model = ConvertModel()
    private var panel: FloatingPanel?
    private var host: NSHostingView<ConvertView>?
    private var changes: AnyCancellable?

    func show(files: [URL]) {
        if !model.running { model.aiAvailable = SubtitleAI.isAvailable }   // 可能刚打开 Apple 智能、模型刚下好
        if !model.running, !files.isEmpty {
            model.clear()
            model.add(files)
        }
        let p = panel ?? make()
        panel = p
        fit()
        if !p.isVisible { p.showCentered() } else { p.makeKeyAndOrderFront(nil) }
    }

    private func make() -> FloatingPanel {
        // 无边框圆角浮窗（同启动器）：没有系统标题栏，高度完全由内容决定
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: ConvertView.width, height: 300), closesOnResignKey: false, borderless: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.isMovableByWindowBackground = false   // 用 dragsWindow() 自己拖（系统的对三指拖移不起作用），两套一起会叠加位移
        let host = NSHostingView(rootView: ConvertView(model: model, choose: { [weak self] in self?.choose() },
                                                       close: { [weak self] in self?.panel?.close() }))
        host.sizingOptions = [.intrinsicContentSize]
        p.contentView = host
        self.host = host
        // 文件增减、选项变化都会改变内容高度：等这一轮更新完再量
        changes = model.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.fit() } }
        return p
    }

    /// 按内容调整窗口高度，顶边不动
    static func frame(fitting size: CGSize, current: NSRect) -> NSRect {
        NSRect(x: current.minX, y: current.maxY - size.height, width: size.width, height: size.height)
    }

    private func fit() {
        guard let panel, let host else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        guard size.height > 0, size != panel.frame.size else { return }
        panel.setFrame(Self.frame(fitting: size, current: panel.frame), display: true)
        panel.invalidateShadow()
    }

    private func choose() {
        let open = NSOpenPanel()
        open.allowsMultipleSelection = true
        open.canChooseDirectories = false
        open.allowedContentTypes = [.image, .movie]
        // 不指定的话系统会从 App 所在的文件夹开始
        let lastKey = "convertLastDirectory"
        open.directoryURL = model.startDirectory(last: UserDefaults.standard.url(forKey: lastKey))
        NSApp.activate(ignoringOtherApps: true)
        open.begin { [weak self] r in
            guard r == .OK else { return }
            if let dir = open.urls.first?.deletingLastPathComponent() { UserDefaults.standard.set(dir, forKey: lastKey) }
            self?.model.add(open.urls)
            self?.panel?.makeKeyAndOrderFront(nil)
        }
    }
}

/// 访达最前面时，读它选中的文件（第一次会问能不能控制访达）
enum FinderSelection {
    static func current() -> [URL] {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return [] }
        let source = """
        tell application "Finder"
            set out to ""
            repeat with f in (selection as alias list)
                set out to out & POSIX path of f & linefeed
            end repeat
            return out
        end tell
        """
        var err: NSDictionary?
        guard let text = NSAppleScript(source: source)?.executeAndReturnError(&err).stringValue else {
            if let err { knotLog("convert: finder selection failed \(err[NSAppleScript.errorNumber] ?? "")") }
            return []
        }
        return text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }
}

struct ConvertView: View {
    static let width: CGFloat = 440
    static let rowHeight: CGFloat = 50
    @ObservedObject var model: ConvertModel
    var choose: () -> Void
    var close: () -> Void
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 12) {
            header.contentShape(Rectangle()).dragsWindow()
            if model.items.isEmpty { dropZone.dragsWindow() } else { list.dragsWindow() }
            if model.hasImages || model.hasVideos { options }
            if !model.items.isEmpty { footer.contentShape(Rectangle()).dragsWindow() }
        }
        .padding(14)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.clear.contentShape(Rectangle()).dragsWindow())   // 四周和各块之间的空隙
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in model.add([url]) }
                }
            }
            return true
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            Text("格式转换").font(.system(size: 13, weight: .semibold))
            if !model.items.isEmpty {
                Text("\(model.items.count) 个文件").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if !model.items.isEmpty {
                headerButton("plus", String(localized: "添加文件"), action: choose)
                headerButton("trash", String(localized: "清空列表")) { model.clear() }
            }
            headerButton("xmark", String(localized: "关闭"), action: close).keyboardShortcut(.cancelAction)
        }
    }

    private func headerButton(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help)
        .disabled(model.running && icon != "xmark")
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.down.doc").font(.system(size: 30, weight: .light)).foregroundStyle(dropping ? Color.accentColor : .secondary)
            VStack(spacing: 4) {
                Text("把图片或视频拖到这里").font(.system(size: 13, weight: .medium))
                Text("图片转 JPG、PNG、HEIC，压缩缩小\n视频压缩、转 MP4、转 GIF、出字幕").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineSpacing(2)
            }
            Button("选择文件…", action: choose).controlSize(.regular)
        }
        .frame(maxWidth: .infinity).frame(height: 220)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(dropping ? 0.08 : 0.035)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            .foregroundStyle(dropping ? Color.accentColor : Color.secondary.opacity(0.35)))
    }

    private var list: some View {
        let visible = CGFloat(min(model.items.count, 5))
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(model.items) { ConvertRow(item: $0, remove: { model.remove($0) }) }
            }
            .padding(4)
        }
        .scrollIndicators(model.items.count > 5 ? .automatic : .never)
        .frame(height: visible * Self.rowHeight + 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(dropping ? Color.accentColor : Color.primary.opacity(0.06), lineWidth: dropping ? 1.5 : 1))
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.hasImages {
                optionRow("图片") {
                    Picker("", selection: $model.imageFormat) {
                        Text("原格式").tag(MediaConverter.ImageFormat?.none)
                        ForEach(MediaConverter.ImageFormat.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 200)
                    Picker("", selection: $model.maxEdge) {
                        Text("原尺寸").tag(Int?.none)
                        ForEach(ConvertModel.edges, id: \.self) { Text("最长 \($0)").tag(Optional($0)) }
                    }
                    .labelsHidden().frame(width: 112)
                }
                if model.imageFormat?.lossy ?? true {
                    optionRow("质量") {
                        Slider(value: $model.quality, in: 0.3...1).controlSize(.small).frame(width: 200)
                        Text("\(Int(model.quality * 100))%").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            if model.hasImages && model.hasVideos { Divider().opacity(0.6) }
            if model.hasVideos {
                optionRow("视频") {
                    Picker("", selection: $model.videoTarget) {
                        ForEach(MediaConverter.VideoTarget.available) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                if model.videoTarget == .gif {
                    optionRow("GIF") {
                        Picker("", selection: $model.gif.fps) {
                            ForEach(MediaConverter.GIFOptions.fpsChoices, id: \.self) { Text("\($0) 帧/秒").tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        Picker("", selection: $model.gif.maxEdge) {
                            ForEach(MediaConverter.GIFOptions.edgeChoices, id: \.self) { Text("最长 \($0)").tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                if model.videoTarget == .subtitles {
                    optionRow("字幕") {
                        Picker("", selection: $model.subtitles.direction) {
                            Text("视频说中文").tag(CaptionDirection.zhToEn)
                            Text("视频说英文").tag(CaptionDirection.enToZh)
                        }
                        .labelsHidden().fixedSize()
                        Picker("", selection: $model.subtitles.content) {
                            ForEach(Subtitles.Content.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    if model.aiAvailable {
                        optionRow("") {
                            Toggle(isOn: $model.subtitles.ai) {
                                Text(model.subtitles.content == .original ? "AI 改错字" : "AI 改错字和翻译").font(.system(size: 12))
                            }
                            .toggleStyle(.checkbox)
                            Text("效果更好，会慢一些").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                    if model.needsLanguagePack {
                        optionRow("") {
                            Button("下载翻译语言包…") { model.downloadLanguagePack() }
                            Text("下好后自动继续").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: Self.width - 28, alignment: .leading)
        .disabled(model.running)
        // 只有底板能拖：挂在整块上的话，调质量滑块时窗口会跟着跑
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.035)).dragsWindow())
    }

    private func optionRow<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
            content()
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            summary.font(.system(size: 11.5)).lineLimit(1)
            Spacer(minLength: 8)
            if !model.outputs.isEmpty && !model.running && !model.pending {
                Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting(model.outputs) }
            }
            Button { Task { await model.run() } } label: {
                Text(model.running ? String(localized: "转换中…") : String(localized: "开始转换")).frame(minWidth: 64)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(model.items.isEmpty || model.running)
        }
        .controlSize(.regular)
    }

    @ViewBuilder private var summary: some View {
        if model.running {
            Text("正在转换 \(model.finished + 1)/\(model.items.count)").foregroundStyle(.secondary)
        } else if !model.items.isEmpty && !model.pending && model.savedBytes > 0 {
            Text("共省下 \(ConvertRow.size(model.savedBytes))").foregroundStyle(.green)
        } else if model.skipped > 0 {
            Text("跳过 \(model.skipped) 个不支持的文件").foregroundStyle(.secondary)
        } else if !model.items.isEmpty {
            Text("保存在原文件旁边").foregroundStyle(.secondary)
        }
    }
}

struct ConvertRow: View {
    let item: ConvertModel.Item
    var remove: (ConvertModel.Item.ID) -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            ConvertThumbnail(url: item.url)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                status.font(.system(size: 11)).lineLimit(1)
            }
            Spacer(minLength: 6)
            accessory
        }
        .padding(.horizontal, 8)
        .frame(height: ConvertView.rowHeight)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hover && item.output != nil ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { if let o = item.output { NSWorkspace.shared.activateFileViewerSelecting([o]) } }
        .help(item.output.map { String(localized: "已存为 \($0.lastPathComponent)，点一下在 Finder 中显示") } ?? "")
    }

    @ViewBuilder private var status: some View {
        switch item.state {
        case .done where item.note != nil: Text(item.note ?? "").foregroundStyle(.secondary)
        case .done: Text("\(Self.size(item.size)) → \(Self.size(item.outputSize))").foregroundStyle(.secondary)
        case .working: Text(item.progress ?? String(localized: "转换中…")).monospacedDigit().foregroundStyle(.secondary)
        case .failed(let m): Text(m).foregroundStyle(.orange)
        case .skipped(let m): Text(m).foregroundStyle(.secondary)
        case .waiting: Text(Self.size(item.size)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var accessory: some View {
        switch item.state {
        case .working: ProgressView().controlSize(.small)
        case .done where item.note != nil:
            if let out = item.output { Button("打开") { NSWorkspace.shared.open(out) }.controlSize(.small) }
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .done:
            if let c = Self.change(from: item.size, to: item.outputSize) {
                badge(c, c.hasPrefix("+") ? .orange : .green)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .skipped: badge(String(localized: "已够小"), .secondary)
        case .failed(let m): Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(m)
        case .waiting:
            Button { remove(item.id) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain).opacity(hover ? 1 : 0).help(String(localized: "移出列表"))
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11.5, weight: .semibold).monospacedDigit()).foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    static func change(from a: Int64?, to b: Int64?) -> String? { MediaConverter.sizeChange(from: a, to: b) }
    static func size(_ bytes: Int64?) -> String { MediaConverter.sizeText(bytes) }
}

/// 列表里的缩略图：QuickLook 生成，生成不了就用文件图标
private struct ConvertThumbnail: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().padding(2)
            }
        }
        .frame(width: 34, height: 34)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(image == nil ? 0 : 0.1)))
        .task(id: url) {
            let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 68, height: 68), scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { image = rep.nsImage }
        }
    }
}

/// 访达右键「服务 → 用 Knot 转换格式」（学 Gifski 的系统服务）：不用开启动器，也不用「控制访达」的权限。
/// 方法名要和 Info.plist 里 NSServices 的 NSMessage 对上
@MainActor
final class ConvertService: NSObject {
    private let open: ([URL]) -> Void
    init(open: @escaping ([URL]) -> Void) { self.open = open }

    @objc func convertFiles(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        knotLog("convert: service \(urls.count) files")
        open(urls)
    }
}
