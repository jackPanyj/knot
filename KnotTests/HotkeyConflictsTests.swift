import Testing
import Carbon.HIToolbox
@testable import Knot

struct HotkeyConflictsTests {
    let ctrlCmdA = KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey))

    @Test func xnipRunningConflictsWithCtrlCmdA() {
        let hit = HotkeyConflicts.conflicts(hotkeys: [.capture: ctrlCmdA], runningBundleIDs: ["com.zzd.Xnip"])
        #expect(hit[.capture] == "Xnip")
    }

    @Test func noConflictWhenXnipNotRunning() {
        #expect(HotkeyConflicts.conflicts(hotkeys: [.capture: ctrlCmdA], runningBundleIDs: ["com.apple.Notes"]).isEmpty)
    }

    @Test func noConflictWhenComboChanged() {
        let other = KeyCombo(keyCode: UInt32(kVK_ANSI_X), modifiers: UInt32(controlKey | cmdKey))
        #expect(HotkeyConflicts.conflicts(hotkeys: [.capture: other], runningBundleIDs: ["com.zzd.Xnip"]).isEmpty)
    }
}
