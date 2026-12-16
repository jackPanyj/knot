import AppKit

enum CaptureMode { case annotate, translate, record }

/// 截完要做什么（工具条上的按钮）
enum CaptureAction: Sendable { case copy, save, pin, ocr, translate, beautify, scroll }

struct CaptureResult {
    let image: CGImage
    var action: CaptureAction = .copy
    /// 全局点坐标
    let selection: CGRect
    let screen: ScreenGeometry
    /// 单击选的窗口（没再拖动 / 改大小时）；录屏时按窗口录
    var windowID: CGWindowID? = nil
}

/// 一次截图：定格所有屏 → 每块屏盖一层遮罩 → 选区 → 结束
@MainActor
final class CaptureSession {
    /// 截图前有焦点的浮窗（翻译窗口），截完还给它
    private weak var previousKey: FloatingPanel?
    enum Phase: Equatable {
        case idle
        case pressing(CGPoint)
        case drawing(CGPoint)
        case moving(CGVector)
        case resizing(Handle)
        case selected
    }

    private(set) static var current: CaptureSession?

    let mode: CaptureMode
    let settings: AppSettings
    private let onFinish: (CaptureResult?) -> Void
    /// 测试里可以直接塞假的屏幕和窗口
    var screens: [FrozenScreen] = []
    var windows: [WindowTarget] = []
    private var overlays: [OverlayWindow] = []

    var phase: Phase = .idle { didSet { changed() } }
    /// 全局点坐标
    private(set) var selection: CGRect?
    private(set) var selectionScreen: FrozenScreen?
    /// 有选区时在选区外按下的位置：拖开才算重新框选
    private var reselectStart: CGPoint?
    /// 单击选中窗口时，单独截的这个窗口（无遮挡）
    private(set) var windowImage: CGImage?
    private(set) var hoverWindow: WindowTarget?
    private(set) var mouse: CGPoint = NSEvent.mouseLocation
    /// 单击选中的窗口；之后拖动或改大小就作废
    private var pickedWindow: WindowTarget?
    /// 标注（选区确定后出现）
    private(set) var annotation: AnnotationController?
    /// 开始标注后选区锁定，不能再拖动或重选
    var isLocked: Bool { annotation?.hasStarted ?? false }

    /// 画面定格之后、铺遮罩之前调用（AppDelegate 用它关掉 Knot 自己的菜单）
    static var afterFreeze: (() -> Void)?

    static func start(mode: CaptureMode, settings: AppSettings, onFinish: @escaping (CaptureResult?) -> Void) {
        guard current == nil else { return }
        knotLog("capture start \(mode), event tracking=\(RunLoop.current.currentMode == .eventTracking)")
        guard Permissions.screenRecording else {
            Permissions.request(.screenRecording)
            onFinish(nil)
            return
        }
        let session = CaptureSession(mode: mode, settings: settings, onFinish: onFinish)
        session.previousKey = NSApp.keyWindow as? FloatingPanel
        FloatingPanel.holdOpen = true
        current = session
        Task { await session.begin() }
    }

    init(mode: CaptureMode, settings: AppSettings, onFinish: @escaping (CaptureResult?) -> Void) {
        self.mode = mode
        self.settings = settings
        self.onFinish = onFinish
    }

    private func begin() async {
        do {
            screens = try await ScreenCapturer.freezeAll()
            windows = (try? await ScreenCapturer.windows()) ?? []
        } catch {
            knotLog("capture failed: \(error)", level: "error")
            finish(nil)
            return
        }
        guard !screens.isEmpty else { finish(nil); return }
        knotLog("capture frozen, closing menus")
        Self.afterFreeze?()
        for screen in screens {
            let w = OverlayWindow(session: self, screen: screen)
            overlays.append(w)
            w.orderFrontRegardless()
        }
        let mouse = NSEvent.mouseLocation
        (overlays.first { $0.frame.contains(mouse) } ?? overlays.first)?.makeKey()
        OverlayCursor.allowBackgroundCursor()
        NSCursor.crosshair.set()
        mouseMoved(to: mouse)
    }

    func screen(at p: CGPoint) -> FrozenScreen? {
        screens.first { $0.frame.contains(p) } ?? screens.min {
            hypot($0.frame.midX - p.x, $0.frame.midY - p.y) < hypot($1.frame.midX - p.x, $1.frame.midY - p.y)
        }
    }

    /// 选区当前应显示的底图（窗口截图优先）
    func baseImage() -> CGImage? {
        if let windowImage { return windowImage }
        guard let selection, let screen = selectionScreen else { return nil }
        let rect = SelectionGeometry.cropRect(selection: selection, screen: screen)
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        return screen.image.cropping(to: rect)
    }

    func overlaysNeedDisplay() { changed() }

    private func changed() {
        overlays.forEach { $0.chrome?.needsDisplay = true }
    }

    // MARK: 鼠标

    func mouseMoved(to p: CGPoint) {
        mouse = p
        if phase == .idle {
            hoverWindow = SelectionGeometry.topWindow(at: p, in: windows)
        }
        changed()
    }

    func mouseDown(at p: CGPoint, clickCount: Int) {
        mouse = p
        if phase == .selected, let selection {
            if clickCount == 2, selection.contains(p) { complete(); return }
            if isLocked { return }
            if let handle = SelectionGeometry.handle(at: p, in: selection) { phase = .resizing(handle); return }
            if selection.contains(p) { phase = .moving(CGVector(dx: p.x - selection.minX, dy: p.y - selection.minY)); return }
            // 选区外：先不动现有选区，拖开了才重新框选，单击什么都不做
            reselectStart = p
            return
        }
        clearSelection()
        hoverWindow = SelectionGeometry.topWindow(at: p, in: windows)
        phase = .pressing(p)
    }

    func mouseDragged(to p: CGPoint) {
        mouse = p
        if let start = reselectStart {
            guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
            reselectStart = nil
            clearSelection()
            phase = .pressing(start)
        }
        switch phase {
        case .pressing(let start):
            guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
            selectionScreen = screen(at: start)
            hoverWindow = nil
            pickedWindow = nil
            phase = .drawing(start)
            setSelection(SelectionGeometry.normalized(from: start, to: p))
        case .drawing(let start):
            setSelection(SelectionGeometry.normalized(from: start, to: p))
        case .moving(let offset):
            guard var r = selection, let frame = selectionScreen?.frame else { return }
            r.origin = CGPoint(x: min(max(p.x - offset.dx, frame.minX), frame.maxX - r.width),
                               y: min(max(p.y - offset.dy, frame.minY), frame.maxY - r.height))
            windowImage = nil
            pickedWindow = nil
            setSelection(r)
        case .resizing(let handle):
            guard let r = selection else { return }
            windowImage = nil
            pickedWindow = nil
            setSelection(SelectionGeometry.resize(r, handle: handle, to: p))
        default: break
        }
    }

    func mouseUp(at p: CGPoint) {
        mouse = p
        if reselectStart != nil { reselectStart = nil; return }
        switch phase {
        case .pressing:
            hoverWindow = SelectionGeometry.topWindow(at: p, in: windows)
            guard let target = hoverWindow, let screen = screen(at: p) else { phase = .idle; return }
            selectionScreen = screen
            setSelection(target.frame)
            pickedWindow = target
            phase = .selected
            let shadow = settings.captureWindowShadow
            if screen.frame.contains(target.frame) && mode == .annotate,
               SelectionGeometry.needsSeparateCapture(target, in: windows, shadow: shadow) {
                Task {
                    let image = try? await ScreenCapturer.captureWindow(target.windowID, shadow: shadow, scale: screen.scale)
                    // 带阴影时尺寸和选区对不上，就不用它
                    guard let image, self.selection == target.frame.intersection(screen.frame),
                          shadow == false || image.width == Int(target.frame.width * screen.scale) else { return }
                    self.windowImage = image
                    self.annotation?.invalidateBaseImage()
                    self.changed()
                }
            }
        case .drawing, .moving, .resizing:
            phase = .selected
        default:
            return
        }
        guard let selection, selection.width >= SelectionGeometry.minSize, selection.height >= SelectionGeometry.minSize else {
            clearSelection()
            phase = .idle
            return
        }
        if mode == .translate || mode == .record { complete(); return }
        if annotation == nil, let overlay = selectionOverlay {
            annotation = AnnotationController(session: self, overlay: overlay)
        }
        annotation?.layout()
    }

    private func setSelection(_ r: CGRect) {
        guard let frame = selectionScreen?.frame else { return }
        let clipped = r.intersection(frame)
        selection = clipped.isNull ? nil : clipped
        annotation?.layout()
        changed()
    }

    private func clearSelection() {
        annotation?.detach()
        annotation = nil
        selection = nil
        selectionScreen = nil
        windowImage = nil
    }

    // MARK: 结束

    func cancel() { finish(nil) }

    /// 用当前选区结束：有标注就画上去
    func complete(action: CaptureAction = .copy) {
        // 录屏：什么都没选就按回车 = 录鼠标所在的整块屏
        if mode == .record, selection == nil, let s = screen(at: mouse) {
            selectionScreen = s
            selection = s.frame
            pickedWindow = nil
        }
        guard let selection, let screen = selectionScreen, let base = baseImage() else { return }
        // 录屏只要位置，用不到截出来的图：给个 1×1 的占位，免得「重新录」一直留着一整屏的画面
        let image = mode == .record ? (base.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1))?.detachedCopy() ?? base)
            : annotation.map { AnnotationRenderer.render(base: base, shapes: $0.model.shapes, scale: screen.scale) } ?? base.detachedCopy()
        finish(CaptureResult(image: image, action: action, selection: selection, screen: screen.geometry,
                             windowID: pickedWindow.flatMap { $0.frame.intersection(screen.frame) == selection ? $0.windowID : nil }))
    }

    /// 遮罩窗口收到的按键
    func handleKey(_ event: NSEvent) {
        if annotation?.handleKey(event) == true { return }
        switch event.keyCode {
        case 53: cancel()
        case 36, 76: complete()
        default: break
        }
    }

    private func finish(_ result: CaptureResult?) {
        annotation?.detach()
        annotation = nil
        overlays.forEach { $0.releaseFrozenImage(); $0.orderOut(nil); $0.close() }
        overlays = []
        screens = []
        windows = []
        windowImage = nil
        Self.current = nil
        NSCursor.arrow.set()
        FloatingPanel.holdOpen = false
        // 截之前开着的翻译窗口还给它焦点（后面要弹的窗口会再抢走）
        if let p = previousKey, p.isVisible { p.makeKey() }
        previousKey = nil
        onFinish(result)
    }

    /// 选区所在屏的遮罩窗口（标注画布挂在这里）
    var selectionOverlay: OverlayWindow? {
        guard let screen = selectionScreen else { return nil }
        return overlays.first { $0.frozen.displayID == screen.displayID }
    }
}
