import AppKit
import AVFoundation
import SwiftUI

/// 录区域时：区域外的整块屏轻微压暗，区域边上一圈白色虚线。鼠标点得穿，开录时排除在画面外
@MainActor
final class RecordingBorderWindow: NSWindow {
    init(around rect: CGRect) {
        let screen = Self.screenFrame(for: rect, screens: NSScreen.screens.map(\.frame))
        super.init(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        // 默认 true：close() 时系统再释放一次，和我们自己持有的引用叠在一起就多释放，停止录屏时整个 App 崩
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hasShadow = false
        let local = rect.offsetBy(dx: -screen.minX, dy: -screen.minY)
        contentView = DimView(hole: local)
    }

    /// 录制区域中心所在的那块屏
    nonisolated static func screenFrame(for rect: CGRect, screens: [CGRect]) -> CGRect {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        return screens.first { $0.contains(c) } ?? screens.first { $0.intersects(rect) } ?? rect
    }

    private final class DimView: NSView {
        let hole: CGRect
        init(hole: CGRect) { self.hole = hole; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.addRect(bounds)
            ctx.addRect(hole)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.25).cgColor)
            ctx.fillPath(using: .evenOdd)
            // 虚线边：先垫一圈淡黑实线，浅色背景上也看得清；再画白色虚线
            let edge = hole.insetBy(dx: -0.5, dy: -0.5)
            ctx.setLineWidth(1)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.stroke(edge)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.setLineDash(phase: 0, lengths: [6, 4])
            ctx.stroke(edge)
        }
    }
}

/// 录完在鼠标所在屏右下角弹出的预览：静音循环播放刚录的视频；点视频用 QuickTime 打开，按住拖出去可以直接拖进 Slack / Finder
@MainActor
final class RecordingToast {
    static let shared = RecordingToast()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    static let autoHide: Duration = .seconds(15)

    func show(_ url: URL) {
        Task { await present(url) }
    }

    private func present(_ url: URL) async {
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
        let natural = (try? await asset.loadTracks(withMediaType: .video).first?.load(.naturalSize)) ?? .zero
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
        let size = Self.previewSize(natural: natural)
        // 第一帧当封面：播放器还没出画面时不是一块黑
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size.width * 2, height: size.height * 2)
        let poster = try? await generator.image(at: .zero).image

        panel?.close()
        let view = PreviewView(url: url, poster: poster, videoSize: size, info: Self.info(duration: duration, bytes: bytes),
                               close: { [weak self] in self?.dismiss() },
                               hovering: { [weak self] inside in inside ? self?.hideTask?.cancel() : self?.scheduleHide() })
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let p = Self.makePanel(content: host)
        // 出在鼠标所在那块屏（多屏时主屏不一定是正在看的那块）
        p.setFrameOrigin(Self.origin(size: host.fittingSize, visibleFrames: NSScreen.screens.map(\.visibleFrame), mouse: NSEvent.mouseLocation))
        p.orderFrontRegardless()
        panel = p
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.autoHide)
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    private func dismiss() {
        hideTask?.cancel()
        panel?.close()
        panel = nil   // 连同播放器一起释放
    }

    /// 「删除」：移到废纸篓（拖给别人之后这份就用不着了；放废纸篓还能找回来）。
    /// 剪贴板里还是这段录屏的话一并清掉，免得之后粘贴出一个已经不在的文件
    @discardableResult
    static func discard(_ url: URL, pasteboard: NSPasteboard = .general,
                        trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Bool {
        do { try trash(url) } catch {
            knotLog("recording trash failed: \(error.localizedDescription)", level: "error")
            return false
        }
        let onBoard = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []).map(\.standardizedFileURL)
        if onBoard.contains(url.standardizedFileURL) { pasteboard.clearContents() }
        knotLog("recording moved to trash")
        return true
    }

    /// 按视频比例缩放，不超过 320×200，小视频不放大
    nonisolated static func previewSize(natural: CGSize) -> CGSize {
        guard natural.width > 0, natural.height > 0 else { return CGSize(width: 320, height: 180) }
        let k = min(1, 320 / natural.width, 200 / natural.height)
        return CGSize(width: (natural.width * k).rounded(), height: (natural.height * k).rounded())
    }

    /// 「0:07 · 5.7 MB」
    nonisolated static func info(duration: Double, bytes: Int64) -> String {
        let t = Int(duration.rounded(.down))
        let time = String(format: "%d:%02d", t / 60, t % 60)
        let f = ByteCountFormatter()
        f.countStyle = .decimal
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return "\(time) · \(f.string(fromByteCount: bytes).replacingOccurrences(of: #"\s"#, with: " ", options: .regularExpression))"
    }

    /// 鼠标所在屏的右下角，留 16pt 边距
    nonisolated static func origin(size: CGSize, visibleFrames: [CGRect], mouse: CGPoint) -> CGPoint {
        guard let vf = visibleFrames.first(where: { $0.contains(mouse) }) ?? visibleFrames.first else { return .zero }
        return CGPoint(x: vf.maxX - size.width - 16, y: vf.minY + 16)
    }

    static func makePanel(content: NSView) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: content.frame.size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .floating
        p.appearance = NSAppearance(named: .darkAqua)
        // Knot 从不变成前台 App：不关掉的话面板一出来就被系统藏起来
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = content
        return p
    }

    private struct PreviewView: View {
        let url: URL
        let poster: CGImage?
        let videoSize: CGSize
        let info: String
        let close: () -> Void
        let hovering: (Bool) -> Void
        @State private var gifState: String?
        @State private var compressState: String?
        @State private var trashFailed = false
        @State private var hover = false

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                LoopingVideo(url: url)
                    .background { if let poster { Image(decorative: poster, scale: 2).resizable().scaledToFill() } }
                    .frame(width: videoSize.width, height: videoSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topTrailing) {
                        Button { close() } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain).padding(6).opacity(hover ? 1 : 0)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { NSWorkspace.shared.open(url); close() }
                    .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                    .help("点击用 QuickTime 打开，按住可以拖进其他 App")
                HStack(spacing: 6) {
                    Image(systemName: "record.circle").foregroundStyle(.red).font(.system(size: 11))
                    Text(info).font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
                    Text("已复制").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                    Spacer(minLength: 8)
                    iconButton("scissors", String(localized: "剪掉头尾")) {
                        close()
                        VideoTrimWindow.open(url) { trimmed in
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.writeObjects([trimmed as NSURL])
                            RecordingToast.shared.show(trimmed)
                        }
                    }
                    iconButton("folder", String(localized: "在 Finder 中显示")) { NSWorkspace.shared.activateFileViewerSelecting([url]); close() }
                    iconButton(trashFailed ? "exclamationmark.triangle" : "trash",
                               trashFailed ? String(localized: "没删掉，可以在 Finder 里手动删") : String(localized: "删除这段录屏（移到废纸篓）")) {
                        if RecordingToast.discard(url) { close() } else { trashFailed = true; hovering(true) }
                    }
                    Button { compress() } label: {
                        Text(compressState ?? String(localized: "压缩")).font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 7).frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .disabled(compressState != nil)
                    .help(String(localized: "压成更小的 MP4（HEVC），画质基本不变，存在同一个目录，并复制到剪贴板"))
                    Button { exportGIF() } label: {
                        Text(gifState ?? "GIF").font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 7).frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .disabled(gifState != nil)
                    .help(String(localized: "转成 GIF，存在同一个目录，并复制到剪贴板"))
                }
                .frame(width: max(videoSize.width, 290))   // 一排 5 个按钮加时长大小，窄视频时也放得下
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.12)))
            .onHover { hover = $0; hovering($0) }
        }

        private func iconButton(_ name: String, _ help: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: name).font(.system(size: 11, weight: .medium))
                    .frame(width: 24, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain).help(help)
        }

        private func compress() {
            hovering(true)
            compressState = String(localized: "压缩中…")
            Task {
                do {
                    let out = try await MediaConverter.compressVideo(url, box: nil, requireSmaller: true)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([out as NSURL])
                    let a = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                    let b = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                    compressState = ConvertRow.change(from: a, to: b).map { String(localized: "\($0) 已复制") } ?? String(localized: "已复制")
                    NSWorkspace.shared.activateFileViewerSelecting([out])
                } catch MediaConverter.ConvertError.notSmaller {
                    compressState = String(localized: "已经够小")
                } catch {
                    compressState = String(localized: "失败")
                }
            }
        }

        private func exportGIF() {
            hovering(true)
            gifState = String(localized: "转换中…")
            Task {
                do {
                    let gif = try await GIFExporter.export(url)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([gif as NSURL])
                    gifState = String(localized: "GIF 已复制")
                    NSWorkspace.shared.activateFileViewerSelecting([gif])
                } catch {
                    gifState = String(localized: "失败")
                }
            }
        }
    }
}

/// 静音循环播放，没有控制条（这样点击、拖拽都由外面处理）
private struct LoopingVideo: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PlayerView { PlayerView(url: url) }
    func updateNSView(_ nsView: PlayerView, context: Context) {}

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?

        init(url: URL) {
            super.init(frame: .zero)
            wantsLayer = true
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer = layer
            player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { player.pause() }
        }
    }
}
