import AppKit
import ScreenCaptureKit
import SwiftUI

/// 长截图的纯逻辑：坐标换算、预览位置
enum ScrollCapture {
    static let previewWidth: CGFloat = 140
    /// 拼出来的长图最多这么高（像素），防止无限滚
    static let maxHeight = 30000

    /// AppKit 全局坐标（左下原点）的选区 → 显示器内的左上原点坐标（ScreenCaptureKit 的 sourceRect）
    nonisolated static func sourceRect(selection: CGRect, displayFrame: CGRect) -> CGRect {
        CGRect(x: selection.minX - displayFrame.minX, y: displayFrame.maxY - selection.maxY,
               width: selection.width, height: selection.height)
    }

    /// 实时预览：选区右边；放不下放左边；都放不下贴屏幕右边
    nonisolated static func previewFrame(selection: CGRect, visible vf: CGRect) -> CGRect {
        let h = min(selection.height, vf.height - 16)
        let top = min(selection.maxY, vf.maxY - 8)
        let y = max(top - h, vf.minY + 8)
        if selection.maxX + 12 + previewWidth <= vf.maxX - 8 {
            return CGRect(x: selection.maxX + 12, y: y, width: previewWidth, height: h)
        }
        if selection.minX - 12 - previewWidth >= vf.minX + 8 {
            return CGRect(x: selection.minX - 12 - previewWidth, y: y, width: previewWidth, height: h)
        }
        return CGRect(x: vf.maxX - 8 - previewWidth, y: y, width: previewWidth, height: h)
    }
}

/// 自动滚动什么时候停
struct AutoScrollPolicy {
    enum Decision: Equatable { case keepGoing, reachedEnd, tooLong, lost }
    let maxHeight: Int
    private var unchanged = 0
    private var lost = 0

    init(maxHeight: Int) { self.maxHeight = maxHeight }

    mutating func record(_ step: ScrollStitcher.Step, height: Int) -> Decision {
        switch step {
        case .appended:
            unchanged = 0; lost = 0
            return height >= maxHeight ? .tooLong : .keepGoing
        case .unchanged:
            unchanged += 1
            return unchanged >= 3 ? .reachedEnd : .keepGoing
        case .lost:
            lost += 1
            return lost >= 6 ? .lost : .keepGoing
        }
    }
}

/// 一次长截图：选区外压暗 + 控制条 + 右侧实时预览；循环截选区、拼接；可以自己滚，也可以让它自动滚
@MainActor
final class ScrollCaptureController {
    final class Model: ObservableObject {
        @Published var auto = false
        @Published var preview: CGImage?
        @Published var pixelSize = CGSize.zero
        @Published var hint: String?
    }

    private(set) static var current: ScrollCaptureController?

    let model = Model()
    private let selection: CGRect
    private let screen: ScreenGeometry
    private let onDone: (CGImage?) -> Void
    private var stitcher: ScrollStitcher?
    private var policy = AutoScrollPolicy(maxHeight: ScrollCapture.maxHeight)
    typealias Grabber = () async -> CGImage?
    /// 准备好之后给出「截一帧」的方法
    private let makeGrabber: () async throws -> Grabber
    private(set) var loop: Task<Void, Never>?
    private var windows: [NSWindow] = []

    static func start(selection: CGRect, screen: ScreenGeometry, onDone: @escaping (CGImage?) -> Void) {
        guard current == nil else { return }
        let c = ScrollCaptureController(selection: selection, screen: screen, onDone: onDone)
        current = c
        c.showWindows()
        Task { await c.begin() }
    }

    init(selection: CGRect, screen: ScreenGeometry, makeGrabber: (() async throws -> Grabber)? = nil, onDone: @escaping (CGImage?) -> Void) {
        self.makeGrabber = makeGrabber ?? { try await Self.screenGrabber(selection: selection, screen: screen) }
        self.selection = selection
        self.screen = screen
        self.onDone = onDone
    }

    // MARK: 窗口

    private func showWindows() {
        let dim = RecordingBorderWindow(around: selection)
        dim.orderFrontRegardless()
        let visible = NSScreen.screens.first { $0.frame.intersects(selection) }?.visibleFrame ?? selection
        let preview = Self.panel(ScrollPreviewView(model: model), frame: ScrollCapture.previewFrame(selection: selection, visible: visible))
        preview.ignoresMouseEvents = true
        preview.orderFrontRegardless()
        let barHost = NSHostingView(rootView: ScrollBarView(model: model, toggleAuto: { [weak self] in self?.toggleAuto() },
                                                             finish: { [weak self] in self?.finish() }, cancel: { [weak self] in self?.cancel() }))
        let size = barHost.fittingSize
        let bar = KeyPanel(contentRect: CGRect(origin: RecordingControlBar.origin(size: size, selection: selection, visibleFrame: visible), size: size),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        Self.style(bar)
        bar.isMovableByWindowBackground = true
        bar.contentView = barHost
        bar.onKey = { [weak self] code in
            switch code {
            case 36, 76: self?.finish(); return true
            case 53: self?.cancel(); return true
            default: return false
            }
        }
        bar.orderFrontRegardless()
        bar.makeKey()
        windows = [dim, preview, bar]
    }

    private static func panel<V: View>(_ view: V, frame: CGRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        style(p)
        p.contentView = NSHostingView(rootView: view)
        return p
    }

    private static func style(_ p: NSPanel) {
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .screenSaver
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.appearance = NSAppearance(named: .darkAqua)
    }

    /// 能接收 ↩ / esc 的控制条
    private final class KeyPanel: NSPanel {
        var onKey: ((UInt16) -> Bool)?
        override var canBecomeKey: Bool { true }
        override func keyDown(with event: NSEvent) {
            if onKey?(event.keyCode) != true { super.keyDown(with: event) }
        }
    }

    // MARK: 截图循环

    private static func screenGrabber(selection: CGRect, screen: ScreenGeometry) async throws -> Grabber {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw CaptureError.windowNotFound }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let c = SCStreamConfiguration()
        c.sourceRect = ScrollCapture.sourceRect(selection: selection, displayFrame: screen.frame)
        c.width = Int((selection.width * screen.scale).rounded())
        c.height = Int((selection.height * screen.scale).rounded())
        c.showsCursor = false
        c.captureResolution = .best
        return { try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c) }
    }

    /// 启动到一半按了 Esc / ↩：后面的步骤不再继续，不然截图循环会在后台一直跑
    private let gate = StartGate()

    func begin() async {
        do {
            let grab = try await gate.step(makeGrabber)
            // 等压暗层、控制条画上去（它们被排除在画面外，但第一帧要等系统合成完）
            try await gate.step { try? await Task.sleep(for: .milliseconds(120)) }
            guard let first = try await gate.step(grab) else { cancel(); return }
            stitcher = ScrollStitcher(first: first, maxHeight: ScrollCapture.maxHeight)
            showPreview(first)
            loop = Task { [weak self] in await self?.run(grab) }
        } catch {
            guard !gate.isStopped else { return }
            knotLog("scroll capture setup failed: \(error)", level: "error")
            cancel()
        }
    }

    /// 比对、拼接、画预览都在后台做：整屏的 5K 画面在主线程上算会卡
    private func run(_ grab: Grabber) async {
        let previewWidth = Int(ScrollCapture.previewWidth * screen.scale)
        while !Task.isCancelled {
            if let frame = await grab(), let before = stitcher {
                let (after, step, preview) = await Task.detached(priority: .userInitiated) {
                    var s = before
                    let step = s.add(frame)
                    guard case .appended = step else { return (s, step, CGImage?.none) }
                    return (s, step, s.makeImage(width: previewWidth))
                }.value
                if Task.isCancelled { return }
                stitcher = after
                if let preview { showPreview(preview) }
                handle(step)
            }
            try? await Task.sleep(for: .milliseconds(model.auto ? 260 : 90))
        }
    }

    private func handle(_ step: ScrollStitcher.Step) {
        guard let stitcher else { return }
        if case .appended = step { model.hint = nil }
        if model.auto {
            switch policy.record(step, height: stitcher.height) {
            case .keepGoing: scrollOnce()
            case .reachedEnd: stopAuto(String(localized: "已滚到底，按 ↩ 完成"))
            case .tooLong: stopAuto(String(localized: "已到最长长度，按 ↩ 完成"))
            case .lost: stopAuto(String(localized: "画面对不上（可能有动画或在加载），可以自己慢慢往下滚"))
            }
        } else if step == .lost {
            model.hint = String(localized: "滚得太快了，慢一点")
        } else if stitcher.height >= ScrollCapture.maxHeight {
            model.hint = String(localized: "已到最长长度，按 ↩ 完成")
        }
    }

    private func showPreview(_ image: CGImage) {
        model.preview = image
        model.pixelSize = CGSize(width: Int(selection.width * screen.scale), height: stitcher?.height ?? 0)
    }

    // MARK: 自动滚动

    private func toggleAuto() {
        if model.auto { stopAuto(nil); return }
        guard Permissions.accessibility else {
            Permissions.request(.accessibility)
            model.hint = String(localized: "自动滚动需要「\(Permissions.accessibilityName())」权限，允许后再点一次")
            return
        }
        // 滚轮事件发给鼠标下面的窗口：先把鼠标挪到选区中间
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: selection.midX, y: mainHeight - selection.midY))
        policy = AutoScrollPolicy(maxHeight: ScrollCapture.maxHeight)
        model.hint = nil
        model.auto = true
        scrollOnce()
    }

    private func stopAuto(_ hint: String?) {
        model.auto = false
        model.hint = hint
    }

    private func scrollOnce() {
        let step = Int32(max(40, selection.height * 0.55))
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -step, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    }

    // MARK: 结束

    func finish() {
        guard !gate.isStopped else { return }
        let stitcher = stitcher
        close()
        Task {
            // 几万像素高的长图，拼起来要一会儿
            let image = await Task.detached(priority: .userInitiated) { stitcher?.makeImage() }.value
            onDone(image)
        }
    }

    func cancel() {
        guard !gate.isStopped else { return }
        close()
        onDone(nil)
    }

    private func close() {
        gate.stop()
        loop?.cancel()
        windows.forEach { $0.close() }
        windows = []
        if Self.current === self { Self.current = nil }
    }
}

struct ScrollBarView: View {
    @ObservedObject var model: ScrollCaptureController.Model
    let toggleAuto: () -> Void
    let finish: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Button(action: toggleAuto) {
                    Label(model.auto ? String(localized: "停止滚动") : String(localized: "自动滚动"),
                          systemImage: model.auto ? "pause.fill" : "arrow.down.to.line")
                }
                Divider().frame(height: 16)
                Button(action: finish) { Label(String(localized: "完成"), systemImage: "checkmark") }
                    .foregroundStyle(.green)
                Divider().frame(height: 16)
                Button(action: cancel) { Image(systemName: "xmark") }
                    .help(String(localized: "取消 esc"))
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            Text(model.hint ?? String(localized: "在选区里往下滚，或点「自动滚动」"))
                .font(.system(size: 11)).foregroundStyle(model.hint == nil ? .secondary : Color.orange)
                .lineLimit(1)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.82)))
        .fixedSize()
    }
}

struct ScrollPreviewView: View {
    @ObservedObject var model: ScrollCaptureController.Model

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.35)
                    if let img = model.preview {
                        // 宽度铺满；太长时只看最下面一截（最新拼上的）
                        let h = geo.size.width * CGFloat(img.height) / CGFloat(max(img.width, 1))
                        Image(decorative: img, scale: 1)
                            .resizable()
                            .frame(width: geo.size.width, height: h)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: h > geo.size.height ? .bottom : .top)
                            .clipped()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Text(verbatim: "\(Int(model.pixelSize.width)) × \(Int(model.pixelSize.height))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(0.7)))
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
    }
}
