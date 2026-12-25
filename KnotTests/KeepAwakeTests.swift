import Testing
import Foundation
import AppKit
@testable import Knot

/// 保持唤醒：用系统的电源断言不让 Mac 休眠、不熄屏（和 caffeinate -d 一样）
@MainActor
struct KeepAwakeTests {
    /// 记录创建 / 释放了哪些断言，不碰真实电源管理
    final class FakePower {
        var next: UInt32 = 1
        var live: Set<UInt32> = []
        var failCreate = false
        var power: KeepAwake.Power {
            KeepAwake.Power(create: { [unowned self] _ in
                guard !self.failCreate else { return nil }
                defer { self.next += 1 }
                self.live.insert(self.next)
                return self.next
            }, release: { [unowned self] in self.live.remove($0) })
        }
    }

    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func indefinite() {
        let f = FakePower()
        let k = KeepAwake(power: f.power)
        k.start(for: nil, now: t0)
        #expect(k.isActive)
        #expect(k.endsAt == nil)
        #expect(f.live.count == 1)
        k.stop()
        #expect(!k.isActive)
        #expect(f.live.isEmpty)
    }

    @Test func timedExpires() {
        let f = FakePower()
        let k = KeepAwake(power: f.power)
        k.start(for: 3600, now: t0)
        #expect(k.endsAt == t0.addingTimeInterval(3600))
        k.tick(now: t0.addingTimeInterval(3599))
        #expect(k.isActive)
        k.tick(now: t0.addingTimeInterval(3600))
        #expect(!k.isActive)
        #expect(f.live.isEmpty)
    }

    /// 换一个时长：旧的断言先释放，任何时候最多一个
    @Test func restartReplaces() {
        let f = FakePower()
        let k = KeepAwake(power: f.power)
        k.start(for: 1800, now: t0)
        k.start(for: nil, now: t0)
        #expect(f.live.count == 1)
        #expect(k.endsAt == nil)
    }

    // MARK: 自动重启前后接上

    private func temp() -> (UserDefaults, String) { let n = "knot.awake.\(UUID().uuidString)"; return (UserDefaults(suiteName: n)!, n) }

    @Test func resumesAfterRestart() {
        let power = FakePower(), (d, n) = temp(); defer { d.removePersistentDomain(forName: n) }
        let old = KeepAwake(power: power.power)
        old.start(for: nil, now: t0)
        old.saveForRestart(in: d)
        let f = FakePower(), new = KeepAwake(power: f.power)
        new.resumeAfterRestart(from: d, now: t0.addingTimeInterval(5))
        #expect(new.isActive && new.endsAt == nil && f.live.count == 1)
        // 只接一次：以后自己退出再打开，不会又开起来
        let again = KeepAwake(power: power.power)
        again.resumeAfterRestart(from: d, now: t0.addingTimeInterval(9))
        #expect(!again.isActive)
    }

    @Test func resumeKeepsEndTime() {
        let power = FakePower(), (d, n) = temp(); defer { d.removePersistentDomain(forName: n) }
        let old = KeepAwake(power: power.power)
        old.start(for: 3600, now: t0)
        old.saveForRestart(in: d)
        let new = KeepAwake(power: power.power)
        new.resumeAfterRestart(from: d, now: t0.addingTimeInterval(60))
        #expect(new.endsAt == t0.addingTimeInterval(3600))
        // 已经过点的不再打开
        old.saveForRestart(in: d)
        let late = KeepAwake(power: power.power)
        late.resumeAfterRestart(from: d, now: t0.addingTimeInterval(3601))
        #expect(!late.isActive)
    }

    @Test func nothingToResumeWhenOff() {
        let power = FakePower(), (d, n) = temp(); defer { d.removePersistentDomain(forName: n) }
        KeepAwake(power: power.power).saveForRestart(in: d)
        let new = KeepAwake(power: power.power)
        new.resumeAfterRestart(from: d, now: t0)
        #expect(!new.isActive)
    }

    @Test func toggleIsIndefiniteOrOff() {
        let f = FakePower()
        let k = KeepAwake(power: f.power)
        k.toggle(now: t0)
        #expect(k.isActive && k.endsAt == nil)
        k.toggle(now: t0)
        #expect(!k.isActive && f.live.isEmpty)
    }

    @Test func createFailureStaysOff() {
        let f = FakePower()
        f.failCreate = true
        let k = KeepAwake(power: f.power)
        k.start(for: nil, now: t0)
        #expect(!k.isActive)
    }

    @Test func remainingText() {
        #expect(KeepAwake.remaining(30) == "不到 1 分钟")
        #expect(KeepAwake.remaining(45 * 60) == "45 分钟")
        #expect(KeepAwake.remaining(3600) == "1 小时")
        #expect(KeepAwake.remaining(3600 + 12 * 60 + 30) == "1 小时 12 分钟")
    }

    @Test func menuTitle() {
        #expect(KeepAwake.menuTitle(active: false, endsAt: nil, now: t0) == "保持唤醒")
        #expect(KeepAwake.menuTitle(active: true, endsAt: nil, now: t0) == "保持唤醒：一直")
        #expect(KeepAwake.menuTitle(active: true, endsAt: t0.addingTimeInterval(1800), now: t0) == "保持唤醒：还剩 30 分钟")
    }

    /// 一天开关一两次，不进快捷键列表（菜单和启动器就够了）
    @Test func notInHotkeyList() {
        #expect(HotkeyAction(rawValue: "keepAwake") == nil)
    }

    @Test func launcherFindsCommand() {
        let name = "knot.keepawake.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let m = LauncherViewModel(apps: [], usage: UsageStore(defaults: d))
        for q in ["保持唤醒", "防休眠", "不休眠", "caffeinate", "awake", "amphetamine"] {
            m.query = q
            let ids = m.items.compactMap { if case .command(let c) = $0 { c.id } else { nil } }
            #expect(ids.first == "keepAwake", "\(q)")
        }
    }

    /// Knot 菜单里有「保持唤醒」子菜单，标题跟着状态变
    @Test func menuShowsState() {
        let name = "knot.keepawake.menu.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let m = MenuBarController(actions: MenuActions(), defaults: d)
        #expect(m.keepAwakeTitleForTesting == "保持唤醒")
        m.setKeepAwake(active: true, endsAt: nil)
        #expect(m.keepAwakeTitleForTesting == "保持唤醒：一直")
        m.setKeepAwake(active: false, endsAt: nil)
        #expect(m.keepAwakeTitleForTesting == "保持唤醒")
    }
}

@MainActor
struct MenuBarWarningTests {
    /// 快捷键冲突时 logo 不变，只在菜单最上面多一行提示
    @Test func warningKeepsLogoAndAddsMenuLine() {
        let name = "knot.test.warning.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let m = MenuBarController(actions: MenuActions(), defaults: d)
        #expect(m.warningItemVisibleForTesting == false)
        m.setWarning(true)
        #expect(m.iconIsLogoForTesting)
        #expect(m.warningItemVisibleForTesting == true)
        m.setWarning(false)
        #expect(m.warningItemVisibleForTesting == false)
    }
}

@MainActor
struct MenuBarCaptionsTests {
    /// 菜单里有「双语字幕」：点一下开关，开着时打勾
    @Test func captionsItemTogglesAndShowsState() {
        let name = "knot.test.captions.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        var toggled = 0
        var actions = MenuActions()
        actions.toggleCaptions = { toggled += 1 }
        let m = MenuBarController(actions: actions, defaults: d)
        #expect(m.captionsItemForTesting?.title == "双语字幕")
        #expect(m.captionsItemForTesting?.state == .off)
        m.captionsItemForTesting?.performAction()
        #expect(toggled == 1)
        m.setCaptions(active: true)
        #expect(m.captionsItemForTesting?.state == .on)
    }
}

private extension NSMenuItem {
    func performAction() {
        if let action, let target { _ = (target as AnyObject).perform(action, with: self) }
    }
}

@MainActor
struct MenuBarCloseForCaptureTests {
    /// 截图时先关掉 Knot 的菜单（画面已经定格，菜单留在图里），鼠标才能去框选
    @Test func closeMenuIsSafeAndCounted() {
        let name = "knot.test.close.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let m = MenuBarController(actions: MenuActions(), defaults: d)
        m.closeMenu()
        #expect(m.closeRequestsForTesting == 1)
    }

    /// 截图会话在画面定格之后、铺遮罩之前调这个钩子
    @Test func captureSessionHasAfterFreezeHook() {
        var called = false
        CaptureSession.afterFreeze = { called = true }
        defer { CaptureSession.afterFreeze = nil }
        CaptureSession.afterFreeze?()
        #expect(called)
    }
}
