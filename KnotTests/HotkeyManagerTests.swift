import Testing
import Carbon.HIToolbox
@testable import Knot

@MainActor
struct HotkeyManagerTests {
    // 用一个不会和真实快捷键冲突的组合
    private let combo = KeyCombo(keyCode: UInt32(kVK_F19), modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))

    @Test func registeringSameComboTwiceReportsConflict() {
        let first = HotkeyManager()
        let second = HotkeyManager()
        defer { first.unregisterAll(); second.unregisterAll() }
        #expect(first.register(combo, for: .capture) {} == true)
        #expect(second.register(combo, for: .clipboard) {} == false)
        #expect(second.failed.contains(.clipboard))
        #expect(first.failed.isEmpty)
    }

    @Test func unregisterFreesCombo() {
        let first = HotkeyManager()
        #expect(first.register(combo, for: .capture) {} == true)
        first.unregisterAll()
        let second = HotkeyManager()
        defer { second.unregisterAll() }
        #expect(second.register(combo, for: .capture) {} == true)
    }
}

