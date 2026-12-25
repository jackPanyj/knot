import AppKit

/// 每块屏一个：铺满整屏、在所有窗口之上、不激活 Knot
final class OverlayWindow: NSPanel {
    /// 只留位置：整屏画面在 contentView 里，关的时候放掉
    let frozen: ScreenGeometry
    /// 跟着 contentView 走，放掉画面时一起释放（它也引用着整屏画面）
    private(set) weak var chrome: OverlayView?

    @MainActor
    init(session: CaptureSession, screen: FrozenScreen) {
        frozen = screen.geometry
        self.session = session
        let chrome = OverlayView(session: session, screen: screen)
        self.chrome = chrome
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        setFrame(screen.frame, display: false)

        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        root.layer?.contents = screen.image
        root.layer?.contentsGravity = .resize
        chrome.frame = root.bounds
        chrome.autoresizingMask = [.width, .height]
        root.addSubview(chrome)
        contentView = root
    }

    private weak var session: CaptureSession?

    /// 关遮罩前调用：关掉的窗口可能还被系统引用着（见 CLAUDE.md），连同上面的视图一起。
    /// 所以整屏画面要主动放掉，视图也要拿出窗口：不然它那两块整屏大小的绘制缓冲一直留着（每截一次多约 45 MB）
    func releaseFrozenImage() {
        chrome?.releaseImage()
        chrome?.layer?.contents = nil
        chrome?.removeFromSuperview()
        contentView?.layer?.contents = nil
        contentView = nil
    }

    override var canBecomeKey: Bool { true }

    /// 按键没被输入框等吃掉时，交给截图会话
    override func keyDown(with event: NSEvent) {
        MainActor.assumeIsolated { session?.handleKey(event) }
    }

    override func flagsChanged(with event: NSEvent) {
        MainActor.assumeIsolated { session?.flagsChanged(keyCode: event.keyCode, flags: event.modifierFlags) }
        super.flagsChanged(with: event)
    }
    override var canBecomeMain: Bool { false }
}
