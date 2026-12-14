import Testing
import AppKit
import Carbon.HIToolbox
@testable import Knot

struct HotkeyRecorderTests {
    @Test func mapsModifiersToCarbon() {
        let combo = HotkeyRecorder.combo(keyCode: UInt16(kVK_ANSI_A), flags: [.control, .command])
        #expect(combo == KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey)))
        #expect(combo?.display == "⌃⌘A")
    }

    @Test func plainLetterIsRejected() {
        #expect(HotkeyRecorder.combo(keyCode: UInt16(kVK_ANSI_A), flags: []) == nil)
        #expect(HotkeyRecorder.combo(keyCode: UInt16(kVK_ANSI_A), flags: [.shift]) == nil)
    }

    @Test func functionKeyAloneIsAllowed() {
        #expect(HotkeyRecorder.combo(keyCode: UInt16(kVK_F5), flags: []) == KeyCombo(keyCode: UInt32(kVK_F5), modifiers: 0))
    }

    @Test func modifierKeyAloneIsIgnored() {
        #expect(HotkeyRecorder.combo(keyCode: UInt16(kVK_Command), flags: [.command]) == nil)
    }
}
