import Testing
import AppKit
import Carbon.HIToolbox
@testable import Knot

@MainActor
struct ColorPickTests {
    /// 4×4 点、2 倍屏：8×8 像素，第 x 列第 y 行（左上角起）的颜色是 (x*16, y*16, 128)
    private func screen(origin: CGPoint = .zero) -> FrozenScreen {
        let side = 8
        var px = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side { for x in 0..<side { px[(y * side + x) * 4] = UInt8(x * 16); px[(y * side + x) * 4 + 1] = UInt8(y * 16); px[(y * side + x) * 4 + 2] = 128 } }
        let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return FrozenScreen(displayID: 1, frame: CGRect(origin: origin, size: CGSize(width: 4, height: 4)), scale: 2, image: image)
    }

    private final class Log { var copied: [String] = []; var finished = 0; var moved: [CGPoint] = [] }

    private func session(_ mode: CaptureMode, _ log: Log, origin: CGPoint = .zero) -> CaptureSession {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "knot-color-\(UUID().uuidString)")!)
        let s = CaptureSession(mode: mode, settings: settings) { _ in log.finished += 1 }
        s.screens = [screen(origin: origin)]
        s.onColor = { log.copied.append($1.string($0)) }
        s.moveCursor = { log.moved.append($0) }
        return s
    }

    private func key(_ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = [], repeating: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: repeating, keyCode: UInt16(code))!
    }

    // MARK: 像素

    @Test func pixelUnderMouse() {
        let g = screen(origin: CGPoint(x: 100, y: 50)).geometry
        // 左上角那个像素：AppKit 坐标 y 朝上
        #expect(g.pixel(at: CGPoint(x: 100.1, y: 53.9)) == PixelPoint(x: 0, y: 0))
        #expect(g.pixel(at: CGPoint(x: 103.9, y: 50.1)) == PixelPoint(x: 7, y: 7))
        // 贴着边或刚出屏：取最近的
        #expect(g.pixel(at: CGPoint(x: 104, y: 50)) == PixelPoint(x: 7, y: 7))
        #expect(g.pixel(at: CGPoint(x: 99, y: 60)) == PixelPoint(x: 0, y: 0))
        for x in 0..<8 { for y in 0..<8 { #expect(g.pixel(at: g.center(of: PixelPoint(x: x, y: y))) == PixelPoint(x: x, y: y)) } }
    }

    @Test func readsPixelColor() {
        let image = screen().image
        #expect(image.srgbPixel(PixelPoint(x: 3, y: 5)) == RGBA(hex: 0x305080))
        #expect(image.srgbPixel(PixelPoint(x: 8, y: 0)) == nil)
    }

    // MARK: 取色

    /// 点一下（松开时）复制并结束；按住拖可以再挪
    @Test func clickCopies() {
        let log = Log(), s = session(.color, log)
        s.mouseDown(at: CGPoint(x: 0.1, y: 3.9), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 1.6, y: 1.4))
        #expect(log.copied.isEmpty && s.selection == nil)
        s.mouseUp(at: CGPoint(x: 1.6, y: 1.4))
        #expect(log.copied == ["#305080"])
        #expect(log.finished == 1)
        #expect(s.screens.isEmpty)
    }

    /// 从启动器点进来的那一下松手，不能算取色
    @Test func strayMouseUpIgnored() {
        let log = Log(), s = session(.color, log)
        s.mouseUp(at: CGPoint(x: 1, y: 1))
        #expect(log.copied.isEmpty && log.finished == 0)
    }

    @Test func returnAndCCopyInColorMode() {
        for e in [key(kVK_Return, "\r"), key(kVK_ANSI_KeypadEnter, "\u{3}"), key(kVK_ANSI_C, "c"), key(kVK_ANSI_C, "c", .command)] {
            let log = Log(), s = session(.color, log)
            s.mouseMoved(to: CGPoint(x: 1.6, y: 1.4))
            s.handleKey(e)
            #expect(log.copied == ["#305080"])
        }
    }

    /// 从启动器按回车进来还没松手：重复的回车不能当成取色
    @Test func heldReturnIgnored() {
        let log = Log(), s = session(.color, log)
        s.handleKey(key(kVK_Return, "\r", repeating: true))
        #expect(log.copied.isEmpty)
    }

    @Test func escapeCancels() {
        let log = Log(), s = session(.color, log)
        s.handleKey(key(kVK_Escape, "\u{1b}"))
        #expect(log.copied.isEmpty && log.finished == 1)
    }

    // MARK: 截图时按 C

    @Test func cInScreenshotCopies() {
        let log = Log(), s = session(.annotate, log)
        s.mouseMoved(to: CGPoint(x: 1.6, y: 1.4))
        s.handleKey(key(kVK_ANSI_C, "c"))
        #expect(log.copied == ["#305080"])
        #expect(log.finished == 1)
    }

    /// 已经选好区域就不再是取色；录屏、扫码、截图翻译里也不管 C
    @Test func cIgnoredElsewhere() {
        let log = Log(), s = session(.annotate, log)
        s.phase = .selected
        s.handleKey(key(kVK_ANSI_C, "c"))
        for mode in [CaptureMode.record, .scan, .translate] { session(mode, log).handleKey(key(kVK_ANSI_C, "c")) }
        #expect(log.copied.isEmpty && log.finished == 0)
    }

    // MARK: 换格式

    @Test func shiftCyclesFormat() {
        let log = Log(), s = session(.color, log)
        s.mouseMoved(to: CGPoint(x: 1.6, y: 1.4))
        s.flagsChanged(keyCode: UInt16(kVK_Shift), flags: .shift)
        s.flagsChanged(keyCode: UInt16(kVK_Shift), flags: [])       // 松开不算
        #expect(s.settings.colorFormat == .rgb)
        #expect(s.colorText == "rgb(48, 80, 128)")
        s.flagsChanged(keyCode: UInt16(kVK_RightShift), flags: .shift)
        #expect(s.settings.colorFormat == .hsl)
    }

    /// 和别的修饰键一起按（系统截图 ⇧⌘4、松开快捷键时剩下的 ⇧）不换
    @Test func shiftWithOthersIgnored() {
        let s = session(.color, Log())
        s.flagsChanged(keyCode: UInt16(kVK_Shift), flags: [.shift, .command])
        s.flagsChanged(keyCode: UInt16(kVK_Control), flags: .shift)
        #expect(s.settings.colorFormat == .hex)
        let r = session(.record, Log())
        r.flagsChanged(keyCode: UInt16(kVK_Shift), flags: .shift)
        #expect(r.settings.colorFormat == .hex)
    }

    @Test func formatIsRemembered() {
        let suite = UserDefaults(suiteName: "knot-color-\(UUID().uuidString)")!
        #expect(AppSettings(defaults: suite).colorFormat == .hex)
        AppSettings(defaults: suite).colorFormat = .oklch
        #expect(AppSettings(defaults: suite).colorFormat == .oklch)
    }

    // MARK: 方向键

    @Test func arrowsMoveOnePixel() {
        let log = Log(), s = session(.color, log)
        s.mouseMoved(to: CGPoint(x: 1.6, y: 1.4))                    // 像素 (3, 5)
        s.handleKey(key(kVK_RightArrow, "\u{F703}"))
        #expect(s.colorText == "#405080")
        s.handleKey(key(kVK_UpArrow, "\u{F700}", repeating: true))   // 按住可以连着挪
        #expect(s.colorText == "#404080")
        s.handleKey(key(kVK_LeftArrow, "\u{F702}"))
        s.handleKey(key(kVK_DownArrow, "\u{F701}"))
        #expect(s.colorText == "#305080")
        #expect(log.moved.count == 4)
        #expect(log.moved.last == s.mouse)
    }

    @Test func arrowsStopAtEdge() {
        let log = Log(), s = session(.color, log)
        s.mouseMoved(to: CGPoint(x: 0.1, y: 3.9))
        s.handleKey(key(kVK_LeftArrow, "\u{F702}"))
        s.handleKey(key(kVK_UpArrow, "\u{F700}"))
        #expect(s.colorText == "#000080")
    }

    // MARK: 遮罩

    /// 取色时不压暗画面、不高亮窗口，只有放大镜
    @Test func overlayShowsOnlyMagnifier() {
        let s = session(.color, Log())
        s.windows = [WindowTarget(windowID: 7, frame: CGRect(x: 0, y: 0, width: 4, height: 4), title: "X")]
        s.mouseMoved(to: CGPoint(x: 1.6, y: 1.4))
        #expect(s.hoverWindow == nil)
        let v = OverlayView(session: s, screen: s.screens[0])
        v.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
        v.refreshLayers()
        #expect(v.dimLayer.isHidden)
        #expect(!v.magnifierLayer.isHidden)
    }

    /// 放大镜和下面的说明：四个角都不出屏、不压住鼠标指着的地方
    @Test func magnifierStaysOnScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        for p in [CGPoint(x: 1, y: 1), CGPoint(x: 799, y: 1), CGPoint(x: 1, y: 599), CGPoint(x: 799, y: 599), CGPoint(x: 400, y: 300), CGPoint(x: 400, y: 150)] {
            let l = MagnifierLayout(mouse: p, side: 120, label: CGSize(width: 190, height: 38), in: bounds)
            #expect(bounds.contains(l.box), "\(p)")
            #expect(bounds.contains(l.label), "\(p)")
            #expect(!l.box.intersects(l.label), "\(p)")
            #expect(!l.box.union(l.label).insetBy(dx: -4, dy: -4).contains(p), "\(p)")
        }
    }

    // MARK: 入口

    @Test func entries() {
        #expect(HotkeyAction.pickColor.title == "取色")
        #expect(AppSettings.defaultHotkeys[.pickColor] == nil)
        #expect(KnotURL.action(URL(string: "knot://pick-color")!) == .hotkey(.pickColor))
        #expect(KnotCLI.Command.color.uiURL == URL(string: "knot://pick-color"))
        #expect(HotkeyAction(rawValue: ToolCommands.pickColor.id) == .pickColor)
        let m = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-color-\(UUID().uuidString)")!))
        for q in ["取色", "quse", "颜色", "吸管", "color", "color picker", "eyedropper"] {
            m.query = q
            #expect(m.items.first == .command(ToolCommands.pickColor), "\(q)")
        }
    }

    @Test nonisolated func cliOpensPicker() async {
        var opened: [URL] = []
        let code = await KnotCLI.run(["color"], cwd: URL(fileURLWithPath: "/tmp"), clipboard: { nil }, out: { _ in }, err: { _ in }, open: { opened.append($0); return true })
        #expect(code == 0)
        #expect(opened == [URL(string: "knot://pick-color")!])
    }
}
