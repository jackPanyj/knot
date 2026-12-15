import Testing
import AppKit
import Carbon.HIToolbox
@testable import Knot

/// 脚本里 knot.openApp / knot.moveWindow 的窗口摆放
@MainActor
struct WindowPlacementTests {
    /// 主屏可见区域（AppKit 坐标，左下原点）：底下 38 点是程序坞，顶上是菜单栏
    private let visible = CGRect(x: 0, y: 38, width: 1512, height: 906)

    @Test func placesTopRightAndTopLeft() {
        #expect(WindowPlacement.frame(anchor: .topRight, width: 0.5, height: 0.5, in: visible) == CGRect(x: 756, y: 38 + 453, width: 756, height: 453))
        #expect(WindowPlacement.frame(anchor: .topLeft, width: 0.5, height: 0.5, in: visible) == CGRect(x: 0, y: 38 + 453, width: 756, height: 453))
    }

    /// 贴顶：横向居中（宽 100% 时就是占满）
    @Test func placesTopAndCenter() {
        let t = WindowPlacement.frame(anchor: .top, width: 1.0, height: 0.8, in: visible)
        #expect(t.origin.x == 0)
        #expect(t.width == 1512)
        #expect(t.maxY == visible.maxY)
        #expect(abs(t.height - 724.8) < 0.001)
        #expect(WindowPlacement.frame(anchor: .center, width: 0.5, height: 0.5, in: visible) == CGRect(x: 378, y: 38 + 226.5, width: 756, height: 453))
    }

    /// 左半屏 / 右半屏：贴边，纵向居中
    @Test func placesLeftAndRight() {
        #expect(WindowPlacement.frame(anchor: .left, width: 0.5, height: 1, in: visible) == CGRect(x: 0, y: 38, width: 756, height: 906))
        #expect(WindowPlacement.frame(anchor: .right, width: 0.5, height: 1, in: visible) == CGRect(x: 756, y: 38, width: 756, height: 906))
    }

    /// 比例超出范围时夹到 10%～100%
    @Test func clampsRatios() {
        let r = WindowPlacement.frame(anchor: .topLeft, width: 3, height: 0, in: visible)
        #expect(r.width == 1512)
        #expect(abs(r.height - 90.6) < 0.001)
    }

    /// 辅助功能接口用左上原点（主屏左上角为 0,0）
    @Test func convertsToAccessibilityCoordinates() {
        let frame = CGRect(x: 756, y: 491, width: 756, height: 453)
        #expect(WindowPlacement.axRect(frame, primaryHeight: 982) == CGRect(x: 756, y: 38, width: 756, height: 453))
    }

    /// 脚本的快捷键也走 HotkeyManager；被占用时返回 false，不算进 Knot 功能的失败列表
    @Test func registersWithLabel() {
        let combo = KeyCombo(keyCode: UInt32(kVK_F18), modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
        let first = HotkeyManager(), second = HotkeyManager()
        defer { first.unregisterAll(); second.unregisterAll() }
        #expect(first.register(combo, label: "script A") {})
        #expect(!second.register(combo, label: "script B") {})
        #expect(second.failed.isEmpty)
    }
}
