import Testing
import Carbon.HIToolbox
import CoreGraphics
@testable import Knot

/// 菜单开着时 Carbon 快捷键收不到：用按键监听把按下的组合对上 Knot 注册过的快捷键
struct MenuHotkeyTests {
    @Test func convertsEventFlagsToCarbonModifiers() {
        let m = MenuKeyTap.carbonModifiers([.maskControl, .maskCommand])
        #expect(m == UInt32(controlKey) | UInt32(cmdKey))
        #expect(MenuKeyTap.carbonModifiers([.maskAlternate, .maskShift]) == UInt32(optionKey) | UInt32(shiftKey))
        #expect(MenuKeyTap.carbonModifiers([]) == 0)
    }

    @Test @MainActor func firesRegisteredComboByKey() {
        let mgr = HotkeyManager()
        var fired = 0
        let combo = KeyCombo(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(controlKey) | UInt32(optionKey) | UInt32(cmdKey) | UInt32(shiftKey))
        let ok = mgr.register(combo, label: "test") { fired += 1 }
        guard ok else { return }   // 被别的 App 占了就跳过
        defer { mgr.unregisterAll() }
        #expect(HotkeyManager.fireMatching(keyCode: combo.keyCode, modifiers: combo.modifiers))
        #expect(fired == 1)
        #expect(!HotkeyManager.fireMatching(keyCode: combo.keyCode, modifiers: UInt32(cmdKey)))
        #expect(fired == 1)
    }
}
