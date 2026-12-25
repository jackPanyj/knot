import AppKit
import Carbon.HIToolbox

/// scan：扫二维码，框选完就结束；color：取色，点一下就结束
enum CaptureMode { case annotate, translate, record, scan, color }

/// 截完要做什么（工具条上的按钮）
enum CaptureAction: Sendable { case copy, save, pin, ocr, translate, beautify, scroll, scanQR }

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

    /// 取到颜色：复制色值，弹出小卡片（测试里换掉，不碰真的剪贴板）
    var onColor: ([RGBA], ColorFormat) -> Void = { ColorCard.shared.show($0, format: $1) }
    /// 按住 ⌥ 连续取到的，还没复制
    private(set) var picked: [RGBA] = []
    /// 方向键挪鼠标（测试里换掉，不动真的鼠标）
    var moveCursor: (CGPoint) -> Void = { p in
        // CG 坐标是左上原点；挪完系统会让鼠标停顿 0.25 秒，第二句让它马上能动
        CGWarpMouseCursorPosition(CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y))
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// 画面定格之后、铺遮罩之前调用（AppDelegate 用它关掉 Knot 自己的菜单）
    static var afterFreeze: (() -> Void)?

    static func start(mode: CaptureMode, settings: AppSettings, onFinish: @escaping (CaptureResult?) -> Void) {
        guard current == nil else { return }
        guard Permissions.screenRecording else {
            Permissions.request(.screenRecording)
            onFinish(nil)
            return
        }
        let session = CaptureSession(mode: mode, settings: settings, onFinish: onFinish)
        session.previousKey = NSApp.keyWindow as? FloatingPanel
        FloatingPanel.holdOpen = true
        ColorCard.shared.close()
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
            screens = try await ScreenCapturer.freezeAll(sRGB: mode == .color)
            windows = mode == .color ? [] : (try? await ScreenCapturer.windows()) ?? []
        } catch {
            knotLog("capture failed: \(error)", level: "error")
            finish(nil)
            return
        }
        guard !screens.isEmpty else { finish(nil); return }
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
        if phase == .idle, mode != .color {
            hoverWindow = SelectionGeometry.topWindow(at: p, in: windows)
        }
        changed()
    }

    func mouseDown(at p: CGPoint, clickCount: Int) {
        mouse = p
        if mode == .color { phase = .pressing(p); return }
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
        if mode == .color { changed(); return }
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

    func mouseUp(at p: CGPoint, flags: NSEvent.ModifierFlags = []) {
        mouse = p
        if mode == .color {
            // 松开才取：按住还能再挪。没在这里按下过的（在启动器上点进来的那一下）不算
            guard case .pressing = phase else { return }
            // 按着 ⌥：先记下，接着取
            if flags.intersection(Self.modifiers) == .option, let c = colorUnderMouse {
                picked.append(c)
                phase = .idle
            } else {
                copyColors()
            }
            return
        }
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
                    let image = try? await ScreenCapturer.captureWindow(target.windowID, scale: screen.scale)
                    guard let image, self.selection == target.frame.intersection(screen.frame) else { return }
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
        if mode == .translate || mode == .record || mode == .scan { complete(); return }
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

    // MARK: 取色

    /// 现在按键能取色：取色模式，或者截图还没开始选
    var canPickColor: Bool { mode == .color || (mode == .annotate && phase == .idle) }

    private static let modifiers: NSEvent.ModifierFlags = [.shift, .command, .option, .control]

    /// 鼠标下那个像素
    private var colorUnderMouse: RGBA? {
        screen(at: mouse).flatMap { $0.image.srgbPixel($0.geometry.pixel(at: mouse)) }
    }

    /// 鼠标下那个像素的色值，按当前格式
    var colorText: String? { colorUnderMouse.map { settings.colorFormat.string($0) } }

    /// 放大镜下面的按键提示；不能取色时没有
    var colorHint: String? {
        guard canPickColor else { return nil }
        if mode != .color { return String(localized: "C 复制颜色 · ⇧ 换格式") }
        return picked.isEmpty ? String(localized: "点击复制 · 按住 ⌥ 取多个 · ⇧ 换格式") : String(localized: "已取 \(picked.count) 个 · 松开 ⌥ 复制")
    }

    /// 复制并结束：已经取的，加上鼠标下这个
    private func copyColors(withCurrent: Bool = true) {
        let colors = picked + (withCurrent ? [colorUnderMouse].compactMap { $0 } : [])
        guard !colors.isEmpty else { return }
        let report = onColor
        finish(nil)
        report(colors, settings.colorFormat)
    }

    /// 挪一个像素（y 往下为正）
    private func nudge(_ dx: Int, _ dy: Int) {
        guard let g = screen(at: mouse)?.geometry else { return }
        let from = g.pixel(at: mouse)
        let to = g.center(of: g.clamped(PixelPoint(x: from.x + dx, y: from.y + dy)))
        moveCursor(to)
        mouseMoved(to: to)
    }

    private func handleColorKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_LeftArrow: nudge(-1, 0)
        case kVK_RightArrow: nudge(1, 0)
        case kVK_UpArrow: nudge(0, -1)
        case kVK_DownArrow: nudge(0, 1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard mode == .color else { return false }
            // 从启动器按回车进来还没松手时会一直重复，不算
            if !event.isARepeat { copyColors(withCurrent: picked.isEmpty) }
        default:
            guard event.charactersIgnoringModifiers?.lowercased() == "c", event.modifierFlags.isDisjoint(with: [.control, .option, .shift]) else { return false }
            if !event.isARepeat { copyColors(withCurrent: picked.isEmpty) }
        }
        return true
    }

    /// 松开 ⌥：连续取的一起复制。单按 ⇧ 换格式；和别的修饰键一起按（⇧⌘4）、松开时都不算
    func flagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if [kVK_Option, kVK_RightOption].contains(Int(keyCode)), !flags.contains(.option), !picked.isEmpty {
            // 鼠标还按着：等它松开，那个也算上
            if case .pressing = phase { return }
            copyColors(withCurrent: false)
            return
        }
        guard canPickColor, [kVK_Shift, kVK_RightShift].contains(Int(keyCode)),
              flags.intersection(Self.modifiers) == .shift else { return }
        settings.colorFormat = settings.colorFormat.next
        changed()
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
        if canPickColor, handleColorKey(event) { return }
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
        selectionScreen = nil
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
