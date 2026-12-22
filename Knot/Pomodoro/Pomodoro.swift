import Foundation

/// 番茄钟：专注 → 休息 → 专注…。专注结束记一个番茄、自动开始休息（每 4 个是长休息）；休息结束停下，等你开始下一个。
/// 时长和今天完成了几个存在 UserDefaults（测试里换成临时的）
@MainActor
final class Pomodoro: ObservableObject {
    static let shared = Pomodoro()

    enum Phase: String, Sendable { case focus, shortBreak, longBreak }

    enum State: Equatable, Sendable {
        case idle
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
    }

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var state: State = .idle
    /// 状态变了、或者每秒走一下（菜单栏和菜单要跟着变）
    var onChange: () -> Void = {}
    /// 一段结束了（发通知、响一声）
    var onPhaseEnd: (Phase) -> Void = { _ in }

    @Published var focusMinutes: Int { didSet { defaults.set(focusMinutes, forKey: "pomodoroFocus") } }
    @Published var shortBreakMinutes: Int { didSet { defaults.set(shortBreakMinutes, forKey: "pomodoroShortBreak") } }
    @Published var longBreakMinutes: Int { didSet { defaults.set(longBreakMinutes, forKey: "pomodoroLongBreak") } }
    /// 每完成几个番茄来一次长休息
    let longBreakEvery = 4

    private let defaults: UserDefaults
    private var timer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        focusMinutes = Self.positive(defaults.integer(forKey: "pomodoroFocus"), or: 25)
        shortBreakMinutes = Self.positive(defaults.integer(forKey: "pomodoroShortBreak"), or: 5)
        longBreakMinutes = Self.positive(defaults.integer(forKey: "pomodoroLongBreak"), or: 15)
    }

    private static func positive(_ v: Int, or d: Int) -> Int { v > 0 ? v : d }

    var isRunning: Bool { if case .running = state { true } else { false } }

    func duration(of p: Phase) -> TimeInterval {
        TimeInterval(60 * (p == .focus ? focusMinutes : p == .shortBreak ? shortBreakMinutes : longBreakMinutes))
    }

    func remaining(now: Date = Date()) -> TimeInterval {
        switch state {
        case .idle: duration(of: phase)
        case .running(let end): max(0, end.timeIntervalSince(now))
        case .paused(let r): r
        }
    }

    /// 这一段走了多少（0～1），给圆环用
    func progress(now: Date = Date()) -> Double {
        let total = duration(of: phase)
        return total > 0 ? min(1, max(0, 1 - remaining(now: now) / total)) : 0
    }

    // MARK: 操作

    /// 开始当前这一段（停着的时候）
    func start(now: Date = Date()) {
        set(state: .running(endsAt: now.addingTimeInterval(duration(of: phase))))
    }

    func pause(now: Date = Date()) {
        guard case .running(let end) = state else { return }
        set(state: .paused(remaining: max(0, end.timeIntervalSince(now))))
    }

    func resume(now: Date = Date()) {
        guard case .paused(let r) = state else { return }
        set(state: .running(endsAt: now.addingTimeInterval(r)))
    }

    /// 停下，回到专注
    func stop() {
        phase = .focus
        set(state: .idle)
    }

    /// 专注跳过不算完成，直接休息；休息跳过回到专注、停着
    func skip(now: Date = Date()) {
        advance(from: phase, completed: false, now: now)
    }

    /// 启动器 / 快捷键：停着 → 开始；在跑 → 暂停；暂停 → 继续
    func toggle(now: Date = Date()) {
        switch state {
        case .idle: start(now: now)
        case .running: pause(now: now)
        case .paused: resume(now: now)
        }
    }

    /// 上一段到点的时间：23:50 开始的番茄过了零点才提醒，要算在前一天那个数里
    private var endedAt: Date?

    /// 每秒走一下：到点就进下一段
    func tick(now: Date = Date()) {
        guard case .running(let end) = state else { return }
        if now >= end {
            let ended = phase
            advance(from: ended, completed: true, now: end)
            endedAt = end
            onPhaseEnd(ended)
        } else {
            onChange()
        }
    }

    private func advance(from p: Phase, completed: Bool, now: Date) {
        if p == .focus {
            var done = completedToday(now: now)
            if completed {
                done += 1
                saveCount(done, now: now)
            }
            phase = completed && done % longBreakEvery == 0 ? .longBreak : .shortBreak
            set(state: .running(endsAt: now.addingTimeInterval(duration(of: phase))))
        } else {
            phase = .focus
            set(state: .idle)
        }
    }

    private func set(state s: State) {
        state = s
        updateTimer()
        onChange()
    }

    private func updateTimer() {
        if isRunning {
            guard timer == nil else { return }
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    // MARK: 今天完成了几个

    private static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func completedToday(now: Date = Date()) -> Int {
        defaults.string(forKey: "pomodoroDay") == Self.dayKey(now) ? defaults.integer(forKey: "pomodoroDone") : 0
    }

    private func saveCount(_ n: Int, now: Date) {
        defaults.set(Self.dayKey(now), forKey: "pomodoroDay")
        defaults.set(n, forKey: "pomodoroDone")
    }

    // MARK: 文字

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    static func phaseTitle(_ p: Phase) -> String {
        switch p {
        case .focus: String(localized: "专注")
        case .shortBreak: String(localized: "短休息")
        case .longBreak: String(localized: "长休息")
        }
    }

    /// 菜单栏图标旁边：一个单色图标（SF Symbols 名）＋剩余时间
    struct Status: Equatable, Sendable {
        var symbol: String
        var text: String
    }

    /// 专注是计时器、休息是杯子、暂停是暂停符号；时间只显示分钟（每分钟变一次，不跳秒），最后一分钟显示秒。没开就不显示
    func status(now: Date = Date()) -> Status? {
        guard state != .idle else { return nil }
        let symbol = if case .paused = state { "pause.fill" } else if phase == .focus { "timer" } else { "cup.and.saucer.fill" }
        return Status(symbol: symbol, text: Self.short(remaining(now: now)))
    }

    /// 25'、24'…最后一分钟 0:45
    static func short(_ seconds: TimeInterval) -> String {
        seconds >= 60 ? "\(Int((seconds / 60).rounded(.up)))'" : String(format: "0:%02d", Int(seconds.rounded(.up)))
    }

    /// 菜单里那一行
    func menuTitle(now: Date = Date()) -> String {
        guard state != .idle else { return String(localized: "番茄钟") }
        let paused = if case .paused = state { String(localized: "（已暂停）") } else { "" }
        return String(localized: "番茄钟：\(Self.phaseTitle(phase)) \(Self.clock(remaining(now: now)))") + paused
    }

    /// 一段结束时的通知文字（结束后 phase 已经是下一段）
    func endMessage(_ ended: Phase) -> (title: String, body: String) {
        if ended == .focus {
            let m = Int(duration(of: phase) / 60)
            return (String(localized: "专注结束，今天第 \(completedToday(now: endedAt ?? Date())) 个番茄"), String(localized: "休息 \(m) 分钟"))
        }
        return (String(localized: "休息结束"), String(localized: "准备好了就开始下一个番茄"))
    }
}
