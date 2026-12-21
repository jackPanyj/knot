import Testing
import CoreGraphics
import Carbon.HIToolbox
@testable import Knot

/// Caps Lock 当 Hyper 键：hidutil 把 Caps Lock 改成 F18，按住 F18 时给其他键加上 ⌘⌥⌃⇧
struct HyperKeyTests {
    private let caps: UInt64 = 0x700000039
    private let f18: UInt64 = 0x70000006D

    // MARK: hidutil 映射

    @Test func parsesHidutilOutput() {
        #expect(HyperKey.parseMapping("(null)\n") == [])
        let out = """
        (
                {
                HIDKeyboardModifierMappingDst = 30064771181;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
        )
        """
        #expect(HyperKey.parseMapping(out) == [HyperKey.Mapping(src: caps, dst: f18)])
    }

    /// 只加 / 删 Knot 这一条，别人设的映射原样保留
    @Test func mergesOnlyOwnEntry() {
        let other = HyperKey.Mapping(src: 0x7000000E0, dst: 0x7000000E3)
        let on = HyperKey.merged([other], enabled: true)
        #expect(on == [other, HyperKey.Mapping(src: caps, dst: f18)])
        #expect(HyperKey.merged(on, enabled: true) == on)
        #expect(HyperKey.merged(on, enabled: false) == [other])
    }

    @Test func buildsHidutilJSON() {
        #expect(HyperKey.json([HyperKey.Mapping(src: caps, dst: f18)])
                == #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771181}]}"#)
        #expect(HyperKey.json([]) == #"{"UserKeyMapping":[]}"#)
    }

    // MARK: 按键改写

    @Test func f18BecomesHyper() {
        var s = HyperKey.State()
        let f18Key = Int64(kVK_F18), l = Int64(kVK_ANSI_L)
        #expect(s.handle(.keyDown, keyCode: l) == .pass)
        #expect(s.handle(.keyDown, keyCode: f18Key) == .swallow)
        #expect(s.handle(.keyDown, keyCode: l) == .addHyper)
        #expect(s.handle(.keyUp, keyCode: l) == .addHyper)
        // 按住时自动重复的 F18 也吞掉
        #expect(s.handle(.keyDown, keyCode: f18Key) == .swallow)
        #expect(s.handle(.keyUp, keyCode: f18Key) == .swallow)
        #expect(s.handle(.keyDown, keyCode: l) == .pass)
        // 修饰键变化事件不动
        #expect(s.handle(.flagsChanged, keyCode: Int64(kVK_Shift)) == .pass)
    }

    /// 监听被系统停过一次、漏掉了 F18 的按下：按系统报告的真实按键状态补上
    @Test func missedF18DownStillAddsHyper() {
        var s = HyperKey.State()
        #expect(s.handle(.keyDown, keyCode: Int64(kVK_ANSI_K), f18Down: true) == .addHyper)
        #expect(s.held)
    }

    /// 漏掉了 F18 的松开：监听被停过后清掉，不会一直带着 Hyper
    @Test func resetClearsStuckHold() {
        var s = HyperKey.State()
        _ = s.handle(.keyDown, keyCode: Int64(kVK_F18))
        s.reset()
        #expect(s.handle(.keyDown, keyCode: Int64(kVK_ANSI_K)) == .pass)
    }

    /// 按键监听跑在单独的线程上：主线程卡住（比如等别的 App 回应辅助功能接口）也不会被系统停掉
    @Test func tapsRunOffTheMainThread() async {
        let onMain = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            EventTapThread.shared.perform { c.resume(returning: Thread.isMainThread) }
        }
        #expect(!onMain)
    }

    /// 挪窗口时等别的 App 回应最多 1 秒，不再按系统默认的 6 秒卡住 Knot
    @Test func accessibilityTimeoutIsShort() {
        #expect(WindowMover.messagingTimeout <= 1)
    }

    @Test func hyperFlagsAreAllFour() {
        let f = HyperKey.hyperFlags
        #expect(f.contains(.maskCommand) && f.contains(.maskAlternate) && f.contains(.maskControl) && f.contains(.maskShift))
    }
}

@MainActor
struct HyperKeySettingTests {
    /// 默认关；开了会记住
    @Test func defaultsOffAndPersists() {
        let name = "knot.hyper.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        let s = AppSettings(defaults: d)
        #expect(s.capsLockHyper == false)
        s.capsLockHyper = true
        #expect(AppSettings(defaults: d).capsLockHyper)
    }
}
