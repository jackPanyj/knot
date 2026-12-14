import Testing
import Carbon.HIToolbox
@testable import Knot

struct SystemShortcutTests {
    private func plist(_ enabled: Bool, key: Int = 49, mods: Int = 1_048_576) -> [String: Any] {
        ["AppleSymbolicHotKeys": ["64": ["enabled": enabled, "value": ["type": "standard", "parameters": [65535, key, mods]]]]]
    }

    @Test func readsSpotlightShortcut() {
        #expect(SystemShortcuts.spotlight(plist(true))?.display == "⌘Space")
        #expect(SystemShortcuts.spotlight(plist(false)) == nil)
        #expect(SystemShortcuts.spotlight(plist(true, mods: 524_288))?.display == "⌥Space")
        #expect(SystemShortcuts.spotlight([:]) == nil)
    }

    /// Spotlight 开着 ⌘Space 时，启动器设成 ⌘Space 就算冲突
    @Test func spotlightCountsAsConflict() {
        let cmdSpace = KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey))
        let c = HotkeyConflicts.conflicts(hotkeys: [.launcher: cmdSpace], runningBundleIDs: [], system: [cmdSpace: "Spotlight"])
        #expect(c[.launcher] == "Spotlight")
    }

    /// Alfred、Raycast 默认都是 ⌥Space
    @Test func alfredAndRaycastOnOptionSpace() {
        let optSpace = KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))
        #expect(HotkeyConflicts.conflicts(hotkeys: [.launcher: optSpace], runningBundleIDs: ["com.runningwithcrayons.Alfred"], system: [:])[.launcher] == "Alfred")
        #expect(HotkeyConflicts.conflicts(hotkeys: [.launcher: optSpace], runningBundleIDs: ["com.raycast.macos"], system: [:])[.launcher] == "Raycast")
        #expect(HotkeyConflicts.conflicts(hotkeys: [.launcher: optSpace], runningBundleIDs: [], system: [:]).isEmpty)
    }
}
