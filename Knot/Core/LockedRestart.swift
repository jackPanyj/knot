import AppKit

/// 屏幕锁没锁
enum ScreenLock {
    static let locked = Notification.Name("com.apple.screenIsLocked")
    static let unlocked = Notification.Name("com.apple.screenIsUnlocked")

    static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}

/// 锁屏后，内存偏高又没在忙，就悄悄重启一次。
/// 设置这类窗口第一次打开时系统加载的界面组件，关掉窗口、清空内容都不还（实测约 37 MB），只有重启能降回来
@MainActor
final class LockedRestart {
    /// 现在的情况和重启动作（测试里换成假的）
    struct Environment {
        var memoryMB: () -> Int
        /// 这次启动后过了多久（秒）
        var uptime: () -> TimeInterval
        var isLocked: () -> Bool
        /// 正在做不能打断的事就返回原因（写日志用，不带窗口标题这类内容）
        var busy: () -> String?
        var restart: () -> Void
    }

    enum Decision: Equatable {
        case restart
        /// 这次不重启；带原因 = 该重启但正忙
        case wait(String?)
    }

    nonisolated static let limitMB = 150
    /// 启动不到一小时不重启：万一哪天一启动就超过上限，也不会一直重启下去
    nonisolated static let minUptime: TimeInterval = 3600

    private let environment: Environment
    private let delay: Duration
    private let retry: Duration
    private var task: Task<Void, Never>?
    private var tokens: [NSObjectProtocol] = []

    /// delay：锁屏后等多久再看（刚锁上就回来的人不受影响）；retry：不能重启时隔多久再看
    init(environment: Environment, delay: Duration = .seconds(15), retry: Duration = .seconds(600)) {
        self.environment = environment
        self.delay = delay
        self.retry = retry
    }

    nonisolated static func decide(memoryMB: Int, uptime: TimeInterval, isLocked: Bool, busy: String?) -> Decision {
        guard isLocked, memoryMB > limitMB, uptime >= minUptime else { return .wait(nil) }
        return busy.map { .wait($0) } ?? .restart
    }

    /// 开始听系统的锁屏、解锁通知
    func start() {
        let center = DistributedNotificationCenter.default()
        tokens = [
            center.addObserver(forName: ScreenLock.locked, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.screenLocked() } },
            center.addObserver(forName: ScreenLock.unlocked, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.screenUnlocked() } },
        ]
    }

    func screenLocked() {
        task?.cancel()
        task = Task { [weak self, delay, retry] in
            var pause = delay
            var logged: String?
            while true {
                // 用睡眠时会停的时钟：合上盖子后再打开，不会一唤醒就到点、正好撞上你解锁
                try? await Task.sleep(for: pause, clock: .suspending)
                guard !Task.isCancelled, let self else { return }
                let e = self.environment, mb = e.memoryMB()
                switch Self.decide(memoryMB: mb, uptime: e.uptime(), isLocked: e.isLocked(), busy: e.busy()) {
                case .restart:
                    knotLog("locked restart: \(mb) MB, restarting")
                    e.restart()
                    return
                case .wait(let reason):
                    if let reason, reason != logged { knotLog("locked restart: \(mb) MB, postponed (\(reason))") }
                    logged = reason
                }
                pause = retry
            }
        }
    }

    func screenUnlocked() {
        task?.cancel()
        task = nil
    }

    // MARK: 窗口

    /// 一直开着、重启后会自己回来的窗口
    static let permanentClasses: Set<String> = [NSStringFromClass(PinnedWidgetWindow.self)]

    /// 这个窗口开着时不能重启（设置、钉图、录屏条、字幕条、弹窗……）。菜单栏图标也是窗口，不算
    static func blocks(_ w: NSWindow, visible: Bool) -> Bool {
        let name = w.className
        guard visible, !permanentClasses.contains(name) else { return false }
        return w.styleMask.contains(.titled) || name == "NSPanel" || name.hasPrefix("Knot.")
    }

    static func blockingWindow(in windows: [NSWindow]) -> NSWindow? {
        windows.first { blocks($0, visible: $0.isVisible || $0.isMiniaturized) }
    }
}

/// 退出后重新打开 Knot
enum AppRelaunch {
    /// sh 的参数：等旧的真退了再开（录屏收尾可能要一会儿），没打开就再试两次。
    /// keepAwake：换手的几秒里没人拦着休眠，先让 caffeinate 顶上
    nonisolated static func arguments(app: String, pid: Int32, background: Bool, keepAwake: Bool) -> [String] {
        let open = "/usr/bin/open \(background ? "-g " : "")\"$0\""
        return ["-c", (keepAwake ? "/usr/bin/caffeinate -d -t 30 & " : "")
                + "while kill -0 $1 2>/dev/null; do sleep 0.2; done; for i in 1 2 3; do \(open) && break; sleep 2; done",
                app, String(pid)]
    }

    @MainActor static func run(background: Bool = false, keepAwake: Bool = false) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = arguments(app: Bundle.main.bundlePath, pid: ProcessInfo.processInfo.processIdentifier, background: background, keepAwake: keepAwake)
        // 没人负责重新打开就别退
        do { try p.run() } catch { knotLog("relaunch failed: \(error)", level: "error"); return }
        NSApp.terminate(nil)
    }
}
