import Foundation
import Testing
@testable import Knot

/// 「把 Caps Lock 当 Hyper 键」去掉后，升级上来的第一次启动把留在系统里的改键撤掉
struct CapsLockCleanupTests {
    private typealias Mapping = CapsLockCleanup.Mapping
    private let own = Mapping(src: 0x700000039, dst: 0x70000006D)
    private let other = Mapping(src: 0x7000000E0, dst: 0x7000000E3)

    /// macOS 26 以前：只有一份列表
    private let listOutput = """
    (
            {
            HIDKeyboardModifierMappingDst = 30064771181;
            HIDKeyboardModifierMappingSrc = 30064771129;
        }
    )
    """
    /// macOS 27：每个键盘设备一行，列表跟在后面
    private let tableOutput = """
    RegistryID  Key                   Value
    1000008c0   UserKeyMapping   (
            {
            HIDKeyboardModifierMappingDst = 30064771299;
            HIDKeyboardModifierMappingSrc = 30064771296;
        },
            {
            HIDKeyboardModifierMappingDst = 30064771181;
            HIDKeyboardModifierMappingSrc = 30064771129;
        }
    )
    100000a23   UserKeyMapping   (
            {
            HIDKeyboardModifierMappingDst = 30064771299;
            HIDKeyboardModifierMappingSrc = 30064771296;
        },
            {
            HIDKeyboardModifierMappingDst = 30064771181;
            HIDKeyboardModifierMappingSrc = 30064771129;
        }
    )
    100000895   UserKeyMapping   (null)
    """

    @Test func readsBothFormats() {
        #expect(CapsLockCleanup.mappings(in: listOutput) == [own])
        #expect(CapsLockCleanup.mappings(in: tableOutput) == [other, own])
        #expect(CapsLockCleanup.mappings(in: "(null)\n") == [])
        #expect(CapsLockCleanup.mappings(in: "RegistryID  Key                   Value\n1000008c0   UserKeyMapping   (null)\n") == [])
    }

    private func freshDefaults() -> UserDefaults {
        let name = "knot.capslock.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// 只撤 Knot 那一条，别的工具设的改键原样留着；做完删掉旧设置，以后不再管
    @Test func removesOnlyOwnMappingOnce() {
        let d = freshDefaults()
        d.set(true, forKey: "capsLockHyper")
        var calls: [[String]] = []
        let run: ([String]) -> String? = { calls.append($0); return $0.contains("--get") ? tableOutput : "" }
        CapsLockCleanup.runOnce(defaults: d, hidutil: run)
        #expect(calls.count == 2)
        #expect(calls.last == ["property", "--set",
                               #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771296,"HIDKeyboardModifierMappingDst":30064771299}]}"#])
        #expect(d.object(forKey: "capsLockHyper") == nil)
        CapsLockCleanup.runOnce(defaults: d, hidutil: run)
        #expect(calls.count == 2)
    }

    /// 开关已经关了、改键却没撤掉（macOS 27 上的老问题）也要清
    @Test func cleansUpEvenIfSwitchWasOff() {
        let d = freshDefaults()
        d.set(false, forKey: "capsLockHyper")
        var sets: [String] = []
        CapsLockCleanup.runOnce(defaults: d) { if $0.contains("--set") { sets.append($0[2]) }; return $0.contains("--get") ? listOutput : "" }
        #expect(sets == [#"{"UserKeyMapping":[]}"#])
    }

    /// 从没用过这个开关：完全不碰系统的改键
    @Test func neverTouchesMappingsForOthers() {
        var calls = 0
        CapsLockCleanup.runOnce(defaults: freshDefaults()) { _ in calls += 1; return "" }
        #expect(calls == 0)
        // 用过，但改键已经不在了：只看不改
        let d = freshDefaults()
        d.set(false, forKey: "capsLockHyper")
        var sets = 0
        CapsLockCleanup.runOnce(defaults: d) { if $0.contains("--set") { sets += 1 }; return "(null)\n" }
        #expect(sets == 0)
        #expect(d.object(forKey: "capsLockHyper") == nil)
    }

    /// hidutil 没跑成：留着旧设置，下次启动再试
    @Test func retriesNextLaunchIfHidutilFails() {
        let d = freshDefaults()
        d.set(true, forKey: "capsLockHyper")
        CapsLockCleanup.runOnce(defaults: d) { _ in nil }
        #expect(d.object(forKey: "capsLockHyper") != nil)
        CapsLockCleanup.runOnce(defaults: d) { $0.contains("--get") ? listOutput : nil }
        #expect(d.object(forKey: "capsLockHyper") != nil)
    }
}
