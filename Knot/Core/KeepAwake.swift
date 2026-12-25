import Foundation
import IOKit.pwr_mgt

/// 保持唤醒：用系统的电源断言不让 Mac 闲置休眠、不熄屏（和 `caffeinate -d` 一样）。
/// Knot 退出或崩溃时系统会自动收回断言，不会一直醒着
@MainActor
final class KeepAwake: ObservableObject {
    /// 创建 / 释放断言（测试里换成假的）
    struct Power {
        var create: (String) -> UInt32?
        var release: (UInt32) -> Void

        nonisolated(unsafe) static let system = Power(create: { reason in
            var id = IOPMAssertionID(0)
            let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id)
            return r == kIOReturnSuccess ? id : nil
        }, release: { IOPMAssertionRelease($0) })
    }

    /// 菜单里可选的时长（秒）；nil = 一直
    static let durations: [TimeInterval?] = [nil, 30 * 60, 3600, 2 * 3600, 5 * 3600]

    @Published private(set) var isActive = false
    /// 到点自动关；nil = 一直保持
    @Published private(set) var endsAt: Date?

    private let power: Power
    private var assertion: UInt32?
    private var timer: Timer?
    /// 状态或剩余时间变了（菜单标题要跟着变）
    var onChange: () -> Void = {}

    init(power: Power = .system) {
        self.power = power
    }

    func start(for duration: TimeInterval?, now: Date = Date()) {
        releaseAssertion()
        guard let id = power.create("Knot: keep awake") else {
            knotLog("keep awake: power assertion failed", level: "error")
            setState(active: false, endsAt: nil)
            return
        }
        assertion = id
        setState(active: true, endsAt: duration.map { now.addingTimeInterval($0) })
        knotLog("keep awake on" + (duration.map { " for \(Int($0 / 60)) min" } ?? ""))
        startTimer()
    }

    func stop() {
        guard isActive || assertion != nil else { return }
        releaseAssertion()
        timer?.invalidate()
        timer = nil
        setState(active: false, endsAt: nil)
        knotLog("keep awake off")
    }

    /// 快捷键 / 启动器：关着就一直保持，开着就关
    func toggle(now: Date = Date()) {
        if isActive { stop() } else { start(for: nil, now: now) }
    }

    /// 到点就关；没到点只刷新剩余时间
    func tick(now: Date = Date()) {
        guard isActive, let endsAt else { return }
        if now >= endsAt { stop() } else { onChange() }
    }

    // MARK: 自动重启前后接上

    private static let resumeKey = "keepAwakeResume"

    /// 自动重启前记下来：0 = 一直保持，其他 = 到点的时间；没开就清掉
    func saveForRestart(in d: UserDefaults = .standard) {
        if isActive { d.set(endsAt?.timeIntervalSince1970 ?? 0, forKey: Self.resumeKey) } else { d.removeObject(forKey: Self.resumeKey) }
    }

    /// 重启后接着保持；只接一次
    func resumeAfterRestart(from d: UserDefaults = .standard, now: Date = Date()) {
        guard let t = d.object(forKey: Self.resumeKey) as? Double else { return }
        d.removeObject(forKey: Self.resumeKey)
        if t == 0 { start(for: nil, now: now); return }
        let left = t - now.timeIntervalSince1970
        if left > 0 { start(for: left, now: now) }
    }

    private func setState(active: Bool, endsAt: Date?) {
        isActive = active
        self.endsAt = endsAt
        onChange()
    }

    private func releaseAssertion() {
        if let assertion { power.release(assertion) }
        assertion = nil
    }

    private func startTimer() {
        timer?.invalidate()
        guard endsAt != nil else { timer = nil; return }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: 文字

    static func remaining(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        guard minutes >= 1 else { return String(localized: "不到 1 分钟") }
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return String(localized: "\(m) 分钟") }
        if m == 0 { return String(localized: "\(h) 小时") }
        return String(localized: "\(h) 小时 \(m) 分钟")
    }

    static func durationTitle(_ d: TimeInterval?) -> String {
        guard let d else { return String(localized: "一直保持") }
        return remaining(d)
    }

    static func menuTitle(active: Bool, endsAt: Date?, now: Date = Date()) -> String {
        guard active else { return String(localized: "保持唤醒") }
        guard let endsAt else { return String(localized: "保持唤醒：一直") }
        return String(localized: "保持唤醒：还剩 \(remaining(endsAt.timeIntervalSince(now)))")
    }
}
