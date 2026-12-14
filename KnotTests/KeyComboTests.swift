import Testing
import Carbon.HIToolbox
@testable import Knot

struct KeyComboTests {
    @Test func displayString() {
        #expect(KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey)).display == "⌃⌘A")
        #expect(KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey)).display == "⌥D")
        #expect(KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(shiftKey | cmdKey)).display == "⇧⌘V")
        #expect(KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)).display == "⌥Space")
    }

    @Test func codableRoundTrip() throws {
        let combo = KeyCombo(keyCode: 2, modifiers: UInt32(optionKey))
        let data = try JSONEncoder().encode(combo)
        #expect(try JSONDecoder().decode(KeyCombo.self, from: data) == combo)
    }
}
