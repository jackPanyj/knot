import Testing
import AppKit
import SwiftUI
import Carbon.HIToolbox
@testable import Knot

/// 启动器里输入颜色值：列出别的写法
@MainActor
struct ColorConversionTests {
    private func rows(_ q: String) -> [String] {
        let m = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-colorconv-\(UUID().uuidString)")!))
        m.query = q
        return m.items.compactMap { if case .color(let f, let c) = $0 { f.string(c) } else { nil } }
    }

    @Test func listsOtherFormats() {
        #expect(rows("#FF3B30") == ["rgb(255, 59, 48)", "hsl(3, 100%, 59%)", "oklch(0.6542 0.2321 28.66)"])
        #expect(rows(" rgb(255,59,48) ") == ["#FF3B30", "hsl(3, 100%, 59%)", "oklch(0.6542 0.2321 28.66)"])
        #expect(rows("oklch(0.6542 0.2321 28.66)").first == "#FF3B30")
    }

    /// 简写不等于完整的 HEX，四种都列
    @Test func shorthandKeepsHex() {
        #expect(rows("#f30").first == "#FF3300")
        #expect(rows("#f30").count == 4)
    }

    @Test func notColors() {
        for q in ["#hello", "FF3B30 是什么", "rgb", "12 usd", "取色"] { #expect(rows(q).isEmpty, "\(q)") }
    }

    /// 颜色排在最前面，回车就是复制；每行的 id 不重复
    @Test func comesFirst() {
        let m = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-colorconv-\(UUID().uuidString)")!))
        m.query = "#FF3B30"
        #expect(m.selected == .color(.rgb, .red))
        #expect(Set(m.items.map(\.id)).count == m.items.count)
    }

    /// 透明度不能在转换时悄悄丢掉
    @Test func keepsAlpha() {
        #expect(rows("#FF6A3D80") == ["rgba(255, 106, 61, 0.502)", "hsla(14, 100%, 62%, 0.502)", "oklch(0.7039 0.1915 37.13 / 0.502)"])
        #expect(rows("rgba(255, 106, 61, 0.5)").first == "#FF6A3D80")
        for f in ColorFormat.allCases {
            let back = ColorText.parse(f.string(RGBA(r: 1, g: 0, b: 0, a: 0.25)))
            #expect(back.map { abs($0.a - 0.25) < 0.003 } == true, "\(f)")
        }
    }

    @Test func joinsSeveral() {
        #expect(ColorFormat.hex.string([.red, .blue]) == "#FF3B30\n#007AFF")
        #expect(ColorFormat.rgb.string([RGBA.red]) == "rgb(255, 59, 48)")
    }
}

/// 按住 ⌥ 连续取
@MainActor
struct MultiColorPickTests {
    private final class Log { var copied: [String] = []; var finished = 0 }

    /// 4×1 点、1 倍屏，四个像素：红、蓝、白、黑
    private func session(_ log: Log, _ mode: CaptureMode = .color) -> CaptureSession {
        let colors: [UInt32] = [0xFF3B30, 0x007AFF, 0xFFFFFF, 0x000000]
        let px: [UInt8] = colors.flatMap { c -> [UInt8] in [UInt8(c >> 16 & 0xFF), UInt8(c >> 8 & 0xFF), UInt8(c & 0xFF), 255] }
        let image = CGImage(width: 4, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 16, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let s = CaptureSession(mode: mode, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-multi-\(UUID().uuidString)")!)) { _ in log.finished += 1 }
        s.screens = [FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 4, height: 1), scale: 1, image: image)]
        s.onColor = { log.copied.append($1.string($0)) }
        s.moveCursor = { _ in }
        return s
    }

    private func click(_ s: CaptureSession, _ x: Int, _ flags: NSEvent.ModifierFlags = []) {
        let p = CGPoint(x: CGFloat(x) + 0.5, y: 0.5)
        s.mouseMoved(to: p)
        s.mouseDown(at: p, clickCount: 1)
        s.mouseUp(at: p, flags: flags)
    }

    private func releaseOption(_ s: CaptureSession) { s.flagsChanged(keyCode: UInt16(kVK_Option), flags: []) }

    private func press(_ s: CaptureSession, _ code: Int, _ chars: String) {
        s.handleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                     characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code))!)
    }

    @Test func releasingOptionCopiesAll() {
        let log = Log(), s = session(log)
        click(s, 0, .option); click(s, 1, .option); click(s, 0, .option)
        #expect(log.copied.isEmpty && log.finished == 0)
        #expect(s.picked == [.red, .blue, .red])
        releaseOption(s)
        #expect(log.copied == ["#FF3B30\n#007AFF\n#FF3B30"])
        #expect(log.finished == 1)
    }

    /// 按着 ⌥ 进来（快捷键带 ⌥）、什么都没取就松开：不结束
    @Test func releaseWithoutPicksDoesNothing() {
        let log = Log(), s = session(log)
        releaseOption(s)
        #expect(log.copied.isEmpty && log.finished == 0)
    }

    /// 最后一下还没松鼠标就先松了 ⌥：等鼠标松开，这个也算上
    @Test func optionReleasedBeforeButton() {
        let log = Log(), s = session(log)
        click(s, 0, .option)
        s.mouseDown(at: CGPoint(x: 1.5, y: 0.5), clickCount: 1)
        releaseOption(s)
        #expect(log.finished == 0)
        s.mouseUp(at: CGPoint(x: 1.5, y: 0.5))
        #expect(log.copied == ["#FF3B30\n#007AFF"])
    }

    /// 回车：就要已经取的这几个，不把鼠标下的也加进去
    @Test func returnTakesOnlyPicked() {
        let log = Log(), s = session(log)
        click(s, 0, .option); click(s, 1, .option)
        s.mouseMoved(to: CGPoint(x: 3.5, y: 0.5))
        press(s, kVK_Return, "\r")
        #expect(log.copied == ["#FF3B30\n#007AFF"])
    }

    @Test func escapeDropsAll() {
        let log = Log(), s = session(log)
        click(s, 0, .option)
        press(s, kVK_Escape, "\u{1b}")
        #expect(log.copied.isEmpty && log.finished == 1)
    }

    /// 只有单独按着 ⌥ 才算连续取（Hyper 键是四个修饰键一起按）
    @Test func otherModifiersPickOne() {
        let log = Log(), s = session(log)
        click(s, 1, [.option, .command, .control, .shift])
        #expect(log.copied == ["#007AFF"])
    }

    /// 截图里 ⌥ 点一下还是截图，不是取色
    @Test func onlyInColorMode() {
        let log = Log(), s = session(log, .annotate)
        click(s, 0, .option)
        #expect(s.picked.isEmpty && log.copied.isEmpty)
    }

    @Test func hintTellsWhatToDo() {
        let s = session(Log())
        #expect(s.colorHint?.contains("⌥") == true)
        click(s, 0, .option); click(s, 1, .option)
        #expect(s.colorHint == "已取 2 个 · 松开 ⌥ 复制")
        #expect(session(Log(), .record).colorHint == nil)
    }

    /// 取了几个之后说明里多一行色块；取得再多也不会越来越宽
    @Test func labelShowsPicked() {
        func size(_ n: Int) -> CGSize {
            MagnifierLabel(color: .red, value: "#FF3B30", trailing: "HEX", hint: "h", picked: Array(repeating: .red, count: n)).size(minWidth: 120)
        }
        #expect(size(1).height > size(0).height)
        #expect(size(200).width <= 200)
    }
}

/// 取完弹出的小卡片
@MainActor
struct ColorCardTests {
    private final class Log { var written: [String] = []; var expired = 0 }

    private func model(_ log: Log, lifetime: Duration = .seconds(60)) -> ColorCardModel {
        let m = ColorCardModel(lifetime: lifetime)
        m.write = { log.written.append($0) }
        m.onExpire = { log.expired += 1 }
        return m
    }

    @Test func showCopiesThenOthersOnDemand() {
        let log = Log(), m = model(log)
        m.show([.red, .blue], format: .hex)
        #expect(log.written == ["#FF3B30\n#007AFF"])
        #expect(m.copied == .hex)
        m.copy(.rgb)
        #expect(log.written.last == "rgb(255, 59, 48)\nrgb(0, 122, 255)")
        #expect(m.copied == .rgb)
    }

    /// 一行只放得下一个色值：多个时写第一个，后面注明还有几个
    @Test func rowText() {
        let m = model(Log())
        m.show([.red], format: .hex)
        #expect(m.text(.hex) == "#FF3B30" && m.extra == 0)
        m.show([.red, .blue, .white], format: .hex)
        #expect(m.text(.hex) == "#FF3B30" && m.extra == 2)
    }

    @Test func disappears() async throws {
        let log = Log(), m = model(log, lifetime: .milliseconds(50))
        m.show([.red], format: .hex)
        for _ in 0..<100 where log.expired == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(log.expired == 1)
    }

    /// 鼠标停在上面不消失，移开再开始数
    @Test func hoverHolds() async throws {
        let log = Log(), m = model(log, lifetime: .milliseconds(50))
        m.show([.red], format: .hex)
        m.hovering = true
        m.copy(.hsl)                       // 点了也不能让它在鼠标底下消失
        try await Task.sleep(for: .milliseconds(300))
        #expect(log.expired == 0)
        m.hovering = false
        for _ in 0..<100 where log.expired == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(log.expired == 1)
    }

    /// 真的点得到：窗口不拿键盘焦点，第一下就要生效。窗口在屏幕外、全透明
    @Test func clickRowCopies() async throws {
        let log = Log(), m = model(log)
        m.show([.red], format: .hex)
        let host = ToolbarHostingView(rootView: ColorCardView(model: m))
        let size = host.fittingSize
        let w = NSPanel(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.alphaValue = 0
        w.contentView = host
        w.orderFrontRegardless()
        defer { w.close() }
        try await Task.sleep(for: .milliseconds(300))
        // 最下面一行是 OKLCH
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: size.width - 40, y: ColorCardView.padding + ColorCardView.rowHeight / 2), modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.postEvent(e, atStart: false)
            try await Task.sleep(for: .milliseconds(30))
        }
        for _ in 0..<50 where log.written.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(log.written.last == "oklch(0.6542 0.2321 28.66)")
        #expect(m.copied == .oklch)
    }
}
