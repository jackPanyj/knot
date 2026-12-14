import AppKit

/// 每块屏一个：铺满整屏、在所有窗口之上、不激活 Knot
final class OverlayWindow: NSPanel {
    let frozen: FrozenScreen
    let chrome: OverlayView

    @MainActor
    init(session: CaptureSession, screen: FrozenScreen) {
        frozen = screen
        self.session = session
        chrome = OverlayView(session: session, screen: screen)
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

    override var canBecomeKey: Bool { true }

    /// 按键没被输入框等吃掉时，交给截图会话
    override func keyDown(with event: NSEvent) {
        MainActor.assumeIsolated { session?.handleKey(event) }
    }
    override var canBecomeMain: Bool { false }
}
