import Testing
import Foundation
@testable import Knot

/// 番茄钟：专注 → 休息 → 专注…；专注结束自动开始休息，休息结束停下等你开始下一个
@MainActor
final class PomodoroTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var suites: [String] = []

    /// 用完把临时的设置文件删掉
    deinit { for n in suites { UserDefaults.standard.removePersistentDomain(forName: n) } }

    /// 每个测试一份独立的 UserDefaults，不碰真实设置
    func make() -> (Pomodoro, UserDefaults, [Pomodoro.Phase]) {
        let name = "knot-pomodoro-\(UUID().uuidString)"
        suites.append(name)
        let d = UserDefaults(suiteName: name)!
        return (Pomodoro(defaults: d), d, [])
    }

    @Test func startsFocusAndCountsDown() {
        let (p, _, _) = make()
        #expect(p.state == .idle)
        p.start(now: t0)
        #expect(p.phase == .focus)
        #expect(p.state == .running(endsAt: t0.addingTimeInterval(25 * 60)))
        #expect(p.remaining(now: t0.addingTimeInterval(60)) == 24 * 60)
        #expect(Pomodoro.clock(24 * 60 + 5) == "24:05")
    }

    @Test func pauseAndResumeKeepsRemaining() {
        let (p, _, _) = make()
        p.start(now: t0)
        p.pause(now: t0.addingTimeInterval(10 * 60))
        #expect(p.state == .paused(remaining: 15 * 60))
        #expect(p.remaining(now: t0.addingTimeInterval(99 * 60)) == 15 * 60)   // 暂停时不走
        p.resume(now: t0.addingTimeInterval(20 * 60))
        #expect(p.state == .running(endsAt: t0.addingTimeInterval(35 * 60)))
    }

    /// 专注结束：记一个番茄，自动开始短休息；休息结束：回到专注、停着等开始
    @Test func focusEndStartsBreakThenStops() {
        let (p, _, _) = make()
        var ended: [Pomodoro.Phase] = []
        p.onPhaseEnd = { ended.append($0) }
        p.start(now: t0)
        p.tick(now: t0.addingTimeInterval(25 * 60))
        #expect(ended == [.focus])
        #expect(p.completedToday(now: t0.addingTimeInterval(25 * 60)) == 1)
        #expect(p.phase == .shortBreak)
        #expect(p.state == .running(endsAt: t0.addingTimeInterval(30 * 60)))
        p.tick(now: t0.addingTimeInterval(30 * 60))
        #expect(ended == [.focus, .shortBreak])
        #expect(p.phase == .focus)
        #expect(p.state == .idle)
    }

    /// 每完成 4 个番茄，休息换成长休息
    @Test func longBreakEveryFour() {
        let (p, _, _) = make()
        var now = t0
        for i in 1...4 {
            p.start(now: now)
            now = now.addingTimeInterval(25 * 60)
            p.tick(now: now)
            #expect(p.phase == (i == 4 ? .longBreak : .shortBreak))
            p.stop()
        }
    }

    /// 跳过：专注跳过不算完成，直接进休息；休息跳过回到专注
    @Test func skip() {
        let (p, _, _) = make()
        p.start(now: t0)
        p.skip(now: t0.addingTimeInterval(60))
        #expect(p.phase == .shortBreak)
        #expect(p.completedToday(now: t0) == 0)
        p.skip(now: t0.addingTimeInterval(120))
        #expect(p.phase == .focus)
        #expect(p.state == .idle)
    }

    /// 启动器 / 快捷键：没开 → 开始；在跑 → 暂停；暂停 → 继续
    @Test func toggle() {
        let (p, _, _) = make()
        p.toggle(now: t0)
        #expect(p.isRunning)
        p.toggle(now: t0.addingTimeInterval(60))
        #expect(p.state == .paused(remaining: 24 * 60))
        p.toggle(now: t0.addingTimeInterval(120))
        #expect(p.isRunning)
    }

    /// 时长可改、存下来；今天完成几个按天记，换一天从 0 开始
    @Test func settingsAndDailyCount() {
        let (p, d, _) = make()
        p.focusMinutes = 50
        p.shortBreakMinutes = 10
        #expect(Pomodoro(defaults: d).focusMinutes == 50)
        p.start(now: t0)
        p.tick(now: t0.addingTimeInterval(50 * 60))
        #expect(p.state == .running(endsAt: t0.addingTimeInterval(60 * 60)))
        #expect(Pomodoro(defaults: d).completedToday(now: t0.addingTimeInterval(50 * 60)) == 1)
        #expect(p.completedToday(now: t0.addingTimeInterval(86400 * 2)) == 0)
    }

    /// 菜单栏：单色图标（专注计时器、休息杯子、暂停）＋只显示分钟，最后一分钟显示秒；没开就不显示
    @Test func status() {
        let (p, _, _) = make()
        #expect(p.status(now: t0) == nil)
        p.start(now: t0)
        #expect(p.status(now: t0.addingTimeInterval(10)) == .init(symbol: "timer", text: "25'"))      // 24:50 → 25'
        #expect(p.status(now: t0.addingTimeInterval(61)) == .init(symbol: "timer", text: "24'"))      // 23:59 → 24'
        #expect(p.status(now: t0.addingTimeInterval(25 * 60 - 45)) == .init(symbol: "timer", text: "0:45"))
        p.pause(now: t0.addingTimeInterval(65))
        #expect(p.status(now: t0.addingTimeInterval(65))?.symbol == "pause.fill")
        p.resume(now: t0.addingTimeInterval(65))
        p.skip(now: t0.addingTimeInterval(70))
        #expect(p.status(now: t0.addingTimeInterval(70)) == .init(symbol: "cup.and.saucer.fill", text: "5'"))
    }

    /// Knot 菜单里的「番茄钟」跟着状态变；菜单栏图标旁边显示倒计时
    @Test func menuShowsState() {
        let name = "knot.pomodoro.menu.\(UUID().uuidString)"
        suites.append(name)
        let m = MenuBarController(actions: MenuActions(), defaults: UserDefaults(suiteName: name)!)
        #expect(m.pomodoroTitleForTesting == "番茄钟")
        #expect(m.statusTitleForTesting == "")
        m.setPomodoro(menuTitle: "番茄钟：专注 24:00", status: .init(symbol: "timer", text: "24'"), state: .running(endsAt: t0))
        #expect(m.pomodoroTitleForTesting == "番茄钟：专注 24:00")
        #expect(m.statusTitleForTesting == " 24'")
        #expect(m.statusIconIsTemplateForTesting)
        #expect(m.pomodoroItemTitlesForTesting == ["暂停", "跳过", "停止"])
        m.setPomodoro(menuTitle: "番茄钟", status: nil, state: .idle)
        #expect(m.statusTitleForTesting == "")
        #expect(m.pomodoroItemTitlesForTesting == ["开始专注"])
    }

    /// 启动器里搜「番茄」「专注」「pomodoro」都能找到
    @Test func launcherCommand() {
        for q in ["番茄", "番茄钟", "专注", "pomodoro", "tomato", "fqz", "fanqie"] {
            #expect(ToolCommands.all.contains { $0.id == ToolCommands.pomodoro.id && AppEntry.bestScore(query: q, keys: $0.keys) != nil }, "\(q)")
        }
    }
}
