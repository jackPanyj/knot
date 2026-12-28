import Testing
import CoreGraphics
import Carbon.HIToolbox
@testable import Knot

/// 单独按一下修饰键（knot.onModifier）：从 flagsChanged / keyDown 事件里认出「按住某个修饰键、松开」，
/// 以及按住期间有没有夹着别的键
struct ModifierTapTests {
    // 设备相关的修饰键位（IOKit 的 NX_DEVICE*KEYMASK），能分出左右
    private let rCmd: UInt64 = 0x10
    private let lCmd: UInt64 = 0x08
    private let rAlt: UInt64 = 0x40

    @Test func parsesKeyNames() {
        #expect(ModifierKey(name: "rightCmd") == .rightCommand)
        #expect(ModifierKey(name: "RightCommand") == .rightCommand)
        #expect(ModifierKey(name: "rightOption") == .rightOption)
        #expect(ModifierKey(name: "rightAlt") == .rightOption)
        #expect(ModifierKey(name: "leftCtrl") == .leftControl)
        #expect(ModifierKey(name: "rightShift") == .rightShift)
        #expect(ModifierKey(name: "fn") == .fn)
        #expect(ModifierKey(name: "Globe") == .fn)
        #expect(ModifierKey(keyCode: Int64(kVK_Function)) == .fn)
        #expect(ModifierKey(keyCode: 179) == .fn)
        #expect(ModifierKey(name: "cmd") == nil)       // 不分左右的写法不认，免得两边都触发
        #expect(ModifierKey(name: "space") == nil)
        #expect(ModifierKey(keyCode: Int64(kVK_RightCommand)) == .rightCommand)
        #expect(ModifierKey(keyCode: Int64(kVK_ANSI_A)) == nil)
    }

    @Test func reportsAloneReleaseWithHoldTime() {
        var s = ModifierTapState()
        #expect(s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: rCmd, at: 10) == nil)
        let r = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: 0, at: 11.5)
        #expect(r == ModifierRelease(key: .rightCommand, held: 1.5, alone: true))
    }

    @Test func keyPressedWhileHeldIsNotAlone() {
        var s = ModifierTapState()
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: rCmd, at: 0)
        _ = s.handle(.keyDown, keyCode: Int64(kVK_ANSI_C), flags: rCmd, at: 0.2)   // 右 ⌘C
        let r = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: 0, at: 0.5)
        #expect(r?.alone == false)
        // 下一次单独按又算单独
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: rCmd, at: 1)
        #expect(s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: 0, at: 2)?.alone == true)
    }

    @Test func clickWhileHeldIsNotAlone() {
        var s = ModifierTapState()
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: rCmd, at: 0)
        _ = s.handle(.leftMouseDown, keyCode: 0, flags: rCmd, at: 0.1)
        #expect(s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: 0, at: 0.5)?.alone == false)
    }

    @Test func twoModifiersTogetherAreNeitherAlone() {
        var s = ModifierTapState()
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: rCmd, at: 0)
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_RightOption), flags: rCmd | rAlt, at: 0.1)
        let opt = s.handle(.flagsChanged, keyCode: Int64(kVK_RightOption), flags: rCmd, at: 0.5)
        let cmd = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: 0, at: 0.6)
        #expect(opt == ModifierRelease(key: .rightOption, held: 0.4, alone: false))
        #expect(cmd == ModifierRelease(key: .rightCommand, held: 0.6, alone: false))
    }

    @Test func leftAndRightCommandAreTracked() {
        var s = ModifierTapState()
        // 按住左 ⌘ 时再按右 ⌘：flags 里左右两位都在；松开右 ⌘ 时左 ⌘ 的位还在
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_Command), flags: lCmd, at: 0)
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: lCmd | rCmd, at: 0.1)
        let right = s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: lCmd, at: 0.3)
        #expect(right?.key == .rightCommand)
        #expect(right?.alone == false)
        let left = s.handle(.flagsChanged, keyCode: Int64(kVK_Command), flags: 0, at: 0.4)
        #expect(left?.key == .leftCommand)
    }

    /// fn（🌐）单独按：flags 里的 maskSecondaryFn 位
    @Test func fnAlone() {
        var s = ModifierTapState()
        _ = s.handle(.flagsChanged, keyCode: Int64(kVK_Function), flags: 0x80_0000, at: 0)
        #expect(s.handle(.flagsChanged, keyCode: Int64(kVK_Function), flags: 0, at: 1) == ModifierRelease(key: .fn, held: 1, alone: true))
    }

    @Test func releaseWithoutPressIsIgnored() {
        var s = ModifierTapState()
        // Knot 启动时就按着的键：只看到松开，不报
        #expect(s.handle(.flagsChanged, keyCode: Int64(kVK_RightCommand), flags: 0, at: 1) == nil)
        // 其他类型的事件不报
        #expect(s.handle(.keyUp, keyCode: Int64(kVK_ANSI_A), flags: 0, at: 1) == nil)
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
}
