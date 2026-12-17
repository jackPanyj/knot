import AppKit
import SwiftUI
import UniformTypeIdentifiers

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

    static let edges = [3840, 2560, 1920, 1280, 800]

    var hasImages: Bool { items.contains { $0.kind == .image } }
    var hasVideos: Bool { items.contains { $0.kind == .video } }
    var outputs: [URL] { items.compactMap { $0.state == .done ? $0.output : nil } }
    var pending: Bool { items.contains { $0.state == .waiting } }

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

    /// 依次转换还没转过的文件；转过的再点一次「开始」会按新选项重转
    func run() async {
        guard !running else { return }
        running = true
        defer { running = false }
        if !pending { for i in items.indices { items[i].state = .waiting; items[i].output = nil; items[i].outputSize = nil } }
        let image = MediaConverter.ImageOptions(format: imageFormat, quality: quality, maxEdge: maxEdge)
        let target = videoTarget, gif = gif, saving = minimumSaving
        for i in items.indices where items[i].state == .waiting {
            items[i].state = .working
            let item = items[i]
            do {
                let out: URL
                switch item.kind {
                case .image: out = try await Task.detached { try MediaConverter.convertImage(item.url, options: image) }.value
                case .video: out = try await MediaConverter.convertVideo(item.url, target: target, gif: gif, minimumSaving: saving)
                }
                items[i].output = out
                items[i].outputSize = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                items[i].state = .done
            } catch MediaConverter.ConvertError.notSmaller {
                items[i].state = .skipped(MediaConverter.ConvertError.notSmaller.localizedDescription)
            } catch {
                items[i].state = .failed(error.localizedDescription)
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

    func show(files: [URL]) {
        if !model.running, !files.isEmpty {
            model.clear()
            model.add(files)
        }
        let p = panel ?? make()
        panel = p
        if !p.isVisible { p.showCentered() } else { p.makeKeyAndOrderFront(nil) }
    }

    private func make() -> FloatingPanel {
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 440), closesOnResignKey: false)
        p.minSize = NSSize(width: 400, height: 340)
        p.contentView = NSHostingView(rootView: ConvertView(model: model, choose: { [weak self] in self?.choose() },
                                                            close: { [weak self] in self?.panel?.close() }))
        return p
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
    @ObservedObject var model: ConvertModel
    var choose: () -> Void
    var close: () -> Void
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("格式转换", systemImage: "arrow.triangle.2.circlepath").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.borderless).keyboardShortcut(.cancelAction)
            }
            fileList
            if model.hasImages || model.hasVideos { options }
            footer
        }
        .padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 26)
        .background(.regularMaterial)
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

    @ViewBuilder private var fileList: some View {
        if model.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
                Text("把图片或视频拖到这里").font(.system(size: 13))
                Text("HEIC、PNG 转 JPG，压缩、缩小图片；MOV 转 MP4，压缩视频，转 GIF").font(.system(size: 11)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("选择文件…", action: choose).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                .foregroundStyle(dropping ? Color.accentColor : Color.secondary.opacity(0.4)))
        } else {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.items) { ConvertRow(item: $0, remove: { model.remove($0) }) }
                }
            }
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(dropping ? 0.08 : 0.04)))
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.hasImages {
                HStack(spacing: 8) {
                    Text("图片").font(.system(size: 12, weight: .medium)).frame(width: 34, alignment: .leading)
                    Picker("", selection: $model.imageFormat) {
                        Text("原格式").tag(MediaConverter.ImageFormat?.none)
                        ForEach(MediaConverter.ImageFormat.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 220)
                    Picker("", selection: $model.maxEdge) {
                        Text("原尺寸").tag(Int?.none)
                        ForEach(ConvertModel.edges, id: \.self) { Text("最长 \($0)").tag(Optional($0)) }
                    }
                    .labelsHidden().frame(width: 110)
                }
                if model.imageFormat?.lossy ?? true {
                    HStack(spacing: 8) {
                        Text("质量").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                        Slider(value: $model.quality, in: 0.3...1).frame(width: 220)
                        Text("\(Int(model.quality * 100))%").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            if model.hasVideos {
                HStack(spacing: 8) {
                    Text("视频").font(.system(size: 12, weight: .medium)).frame(width: 34, alignment: .leading)
                    Picker("", selection: $model.videoTarget) {
                        ForEach(MediaConverter.VideoTarget.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                if model.videoTarget == .gif {
                    HStack(spacing: 8) {
                        Text("GIF").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                        Picker("", selection: $model.gif.fps) {
                            ForEach(MediaConverter.GIFOptions.fpsChoices, id: \.self) { Text("\($0) 帧/秒").tag($0) }
                        }
                        .labelsHidden().frame(width: 106)
                        Picker("", selection: $model.gif.maxEdge) {
                            ForEach(MediaConverter.GIFOptions.edgeChoices, id: \.self) { Text("最长 \($0)").tag($0) }
                        }
                        .labelsHidden().frame(width: 106)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(model.running)
    }

    private var footer: some View {
        HStack {
            if model.skipped > 0 {
                Text("跳过 \(model.skipped) 个不支持的文件").font(.system(size: 11)).foregroundStyle(.secondary)
            } else if !model.items.isEmpty {
                Text("存在原文件旁边，不覆盖原文件").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if !model.items.isEmpty {
                Button("清空") { model.clear() }.disabled(model.running)
                Button("添加…", action: choose).disabled(model.running)
            }
            if !model.outputs.isEmpty && !model.running && !model.pending {
                Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting(model.outputs) }
            }
            Button(model.running ? String(localized: "转换中…") : String(localized: "开始转换")) { Task { await model.run() } }
                .keyboardShortcut(.defaultAction)
                .disabled(model.items.isEmpty || model.running)
        }
    }
}

struct ConvertRow: View {
    let item: ConvertModel.Item
    var remove: (ConvertModel.Item.ID) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                status.font(.system(size: 10.5)).lineLimit(1)
            }
            Spacer(minLength: 4)
            switch item.state {
            case .working: ProgressView().controlSize(.small)
            case .done:
                Button { if let o = item.output { NSWorkspace.shared.activateFileViewerSelecting([o]) } } label: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }.buttonStyle(.borderless).help(String(localized: "在 Finder 中显示"))
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .skipped: Image(systemName: "equal.circle").foregroundStyle(.secondary).help(String(localized: "原文件已经够小，没有生成新文件"))
            case .waiting:
                Button { remove(item.id) } label: { Image(systemName: "minus.circle").foregroundStyle(.secondary) }.buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
    }

    @ViewBuilder private var status: some View {
        switch item.state {
        case .done:
            if let o = item.output {
                HStack(spacing: 6) {
                    Text("→ \(o.lastPathComponent)  \(ConvertRow.size(item.size)) → \(ConvertRow.size(item.outputSize))").foregroundStyle(.secondary)
                    if let c = ConvertRow.change(from: item.size, to: item.outputSize) {
                        Text(c).foregroundStyle(c.hasPrefix("+") ? Color.orange : Color.green)
                    }
                }
            }
        case .failed(let m): Text(m).foregroundStyle(.orange)
        case .skipped(let m): Text(m).foregroundStyle(.secondary)
        default: Text(ConvertRow.size(item.size)).foregroundStyle(.secondary)
        }
    }

    /// 体积变化：-62% / +130%；差不多（±1% 以内）就不显示
    static func change(from a: Int64?, to b: Int64?) -> String? {
        guard let a, let b, a > 0 else { return nil }
        let pct = Int((Double(b - a) / Double(a) * 100).rounded())
        guard abs(pct) >= 1 else { return nil }
        return pct > 0 ? "+\(pct)%" : "\(pct)%"
    }

    static func size(_ bytes: Int64?) -> String {
        bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—"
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
