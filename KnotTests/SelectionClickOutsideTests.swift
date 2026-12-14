import Testing
import AppKit
@testable import Knot

@MainActor
struct SelectionClickOutsideTests {
    private func session() -> CaptureSession {
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-sel-\(UUID().uuidString)")!), onFinish: { _ in })
        s.screens = [FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, image: ctx.makeImage()!)]
        // 鼠标底下有个窗口：之前单击选区外会自动选中它
        s.windows = [WindowTarget(windowID: 7, frame: CGRect(x: 600, y: 500, width: 300, height: 200), title: "X")]
        // 先拖出一个选区
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 300, y: 250))
        s.mouseUp(at: CGPoint(x: 300, y: 250))
        return s
    }

    /// 选区外单击：选区不变（不清掉、不跳到鼠标下的窗口）
    @Test func clickOutsideKeepsSelection() {
        let s = session()
        let before = s.selection
        #expect(before == CGRect(x: 100, y: 100, width: 200, height: 150))
        s.mouseDown(at: CGPoint(x: 700, y: 600), clickCount: 1)
        #expect(s.selection == before)          // 按下时也不清
        s.mouseUp(at: CGPoint(x: 700, y: 600))
        #expect(s.selection == before)
        #expect(s.phase == .selected)
    }

    /// 选区外按住拖：重新框选
    @Test func dragOutsideStartsNewSelection() {
        let s = session()
        s.mouseDown(at: CGPoint(x: 500, y: 400), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 650, y: 520))
        s.mouseUp(at: CGPoint(x: 650, y: 520))
        #expect(s.selection == CGRect(x: 500, y: 400, width: 150, height: 120))
        #expect(s.phase == .selected)
    }

    /// 开始标注（锁定）后选区外显示普通箭头
    @Test func lockedOutsideShowsArrow() {
        let sel = CGRect(x: 100, y: 100, width: 200, height: 100)
        #expect(OverlayCursor.kind(at: CGPoint(x: 10, y: 10), selection: sel, locked: true, dragging: nil) == .arrow)
        #expect(OverlayCursor.kind(at: CGPoint(x: 200, y: 150), selection: sel, locked: true, dragging: nil) == .crosshair)
    }
}
