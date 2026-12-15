import Testing
import AppKit
import Carbon.HIToolbox
@testable import Knot

/// App 快捷键：按一下打开某个 App，并把窗口摆到主屏的固定位置（替代 Hammerspoon 的常见用法）
@MainActor
struct AppHotkeyTests {
    private func freshDefaults() -> UserDefaults {
        let name = "knot.apphotkey.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// 主屏可见区域（AppKit 坐标，左下原点）：底下 38 点是程序坞，顶上是菜单栏
    private let visible = CGRect(x: 0, y: 38, width: 1512, height: 906)

    @Test func placesTopRightAndTopLeft() {
        let r = WindowPlacement.frame(anchor: .topRight, width: 0.5, height: 0.5, in: visible)
        #expect(r == CGRect(x: 756, y: 38 + 453, width: 756, height: 453))
        let l = WindowPlacement.frame(anchor: .topLeft, width: 0.5, height: 0.5, in: visible)
        #expect(l == CGRect(x: 0, y: 38 + 453, width: 756, height: 453))
    }

    /// 贴顶：横向居中（宽 100% 时就是占满）
    @Test func placesTopAndCenter() {
        let t = WindowPlacement.frame(anchor: .top, width: 1.0, height: 0.8, in: visible)
        #expect(t?.origin.x == 0)
        #expect(t?.width == 1512)
        #expect(t?.maxY == visible.maxY)
        #expect(abs((t?.height ?? 0) - 724.8) < 0.001)
        let c = WindowPlacement.frame(anchor: .center, width: 0.5, height: 0.5, in: visible)
        #expect(c == CGRect(x: 378, y: 38 + 226.5, width: 756, height: 453))
    }

    /// 只打开不摆放
    @Test func noneKeepsWindowWhereItIs() {
        #expect(WindowPlacement.frame(anchor: .none, width: 0.5, height: 0.5, in: visible) == nil)
    }

    /// 比例超出范围时夹到 10%～100%
    @Test func clampsRatios() {
        let r = WindowPlacement.frame(anchor: .topLeft, width: 3, height: 0, in: visible)
        #expect(r?.width == 1512)
        #expect(abs((r?.height ?? 0) - 90.6) < 0.001)
    }

    /// 辅助功能接口用左上原点（主屏左上角为 0,0）
    @Test func convertsToAccessibilityCoordinates() {
        let frame = CGRect(x: 756, y: 491, width: 756, height: 453)
        #expect(WindowPlacement.axRect(frame, primaryHeight: 982) == CGRect(x: 756, y: 38, width: 756, height: 453))
    }

    @Test func settingsPersist() {
        let d = freshDefaults()
        let s = AppSettings(defaults: d)
        #expect(s.appHotkeys.isEmpty)
        let combo = KeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey))
        s.appHotkeys = [AppHotkey(bundleID: "com.example.chat", name: "Chat", combo: combo, anchor: .topRight, width: 0.5, height: 0.5)]
        let again = AppSettings(defaults: d)
        #expect(again.appHotkeys == s.appHotkeys)
        #expect(again.appHotkeys.first?.combo?.display == "⌃⌥⇧⌘L")
    }

    /// 和 Knot 自己的快捷键、或者两条 App 快捷键之间撞了，要标出来
    @Test func findsConflicts() {
        let hyperL = KeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey))
        let a = AppHotkey(bundleID: "a", name: "A", combo: hyperL)
        let b = AppHotkey(bundleID: "b", name: "B", combo: hyperL)
        let c = AppHotkey(bundleID: "c", name: "C", combo: AppSettings.defaultHotkeys[.capture])
        let d = AppHotkey(bundleID: "d", name: "D", combo: nil)
        let found = AppHotkeyConflicts.find([a, b, c, d], knot: AppSettings.defaultHotkeys)
        #expect(found[a.id] == "B")
        #expect(found[b.id] == "A")
        #expect(found[c.id] == HotkeyAction.capture.title)
        #expect(found[d.id] == nil)
    }

    /// App 快捷键也走 HotkeyManager；被占用时返回 false，不算进 Knot 功能的失败列表
    @Test func registersWithLabel() {
        let combo = KeyCombo(keyCode: UInt32(kVK_F18), modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
        let first = HotkeyManager(), second = HotkeyManager()
        defer { first.unregisterAll(); second.unregisterAll() }
        #expect(first.register(combo, label: "app A") {})
        #expect(!second.register(combo, label: "app B") {})
        #expect(second.failed.isEmpty)
    }
}
