import AppKit

/// 不抢焦点的浮窗：显示时不会把 Knot 变成前台 App，关掉后焦点留在原来的 App
final class FloatingPanel: NSPanel {
    /// 失焦时自动关闭（翻译窗口「钉住」时设为 false）
    var closesOnResignKey: Bool
    var onClose: (() -> Void)?
    /// esc：返回 true 表示已处理（比如从详情页返回），否则关闭
    var onCancel: (() -> Bool)?
    /// 截图期间为 true：截图遮罩抢走焦点时浮窗不自动关（不然截不到翻译窗口）
    @MainActor static var holdOpen = false

    /// borderless：不要系统窗框，圆角和阴影由内容自己画（启动器用）
    init(contentRect: NSRect, closesOnResignKey: Bool, borderless: Bool = false) {
        self.closesOnResignKey = closesOnResignKey
        super.init(contentRect: contentRect,
                   styleMask: borderless ? [.nonactivatingPanel, .fullSizeContentView] : [.nonactivatingPanel, .titled, .fullSizeContentView, .resizable],
                   backing: .buffered, defer: false)
        hasShadow = true
        isFloatingPanel = true
        level = .floating
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // 启动器、翻译窗口按深色设计（同 Raycast）：系统是浅色模式时毛玻璃会发灰，所以固定深色
        if borderless { appearance = NSAppearance(named: .darkAqua) }
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// 在鼠标附近显示并接收键盘输入
    func showNearMouse() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        setFrameOrigin(PanelPlacement.origin(for: frame.size, near: mouse, in: visible))
        makeKeyAndOrderFront(nil)
    }

    /// 在当前屏幕居中偏上显示
    func showCentered() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            setFrameOrigin(CGPoint(x: visible.midX - frame.width / 2, y: visible.minY + visible.height * 0.62 - frame.height / 2))
        }
        makeKeyAndOrderFront(nil)
        invalidateShadow()
    }

    override func resignKey() {
        super.resignKey()
        if closesOnResignKey && !Self.holdOpen { close() }
    }

    override func close() {
        super.close()
        onClose?()
    }

    override func cancelOperation(_ sender: Any?) {
        if onCancel?() == true { return }
        close()
    }

    /// ⌘X / ⌘C / ⌘V / ⌘A / ⌘Z：浮窗不激活 App，主菜单的快捷键不一定收得到
    /// ⌘, 打开设置（AppDelegate 注入）
    static var openSettings: (() -> Void)?

    /// ⌘,：按键位（43）或字符认（中文输入法可能给全角「，」），忽略大写锁定；带 ⇧⌥⌃ 的不算
    static func isCommandComma(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command else { return false }
        return e.keyCode == 43 || [",", "，"].contains(e.charactersIgnoringModifiers ?? "")
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, Self.isCommandComma(event), let open = Self.openSettings {
            // 先开设置再关浮窗：反过来的话焦点先还给别的 App，设置窗口可能开在它后面
            open()
            close()
            return true
        }
        if event.type == .keyDown, let action = MainMenu.editAction(chars: event.charactersIgnoringModifiers, flags: event.modifierFlags),
           NSApp.sendAction(action, to: nil, from: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
