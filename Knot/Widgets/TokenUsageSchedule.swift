import Foundation

/// 每小时在后台读一次新增的 AI 用量记录，按天记进存档：记录文件被删（比如清理 worktree）之前先记下来。
/// 只读本机记录，不联网；用系统的后台任务调度，系统可以推迟到空闲时再跑，睡眠时不跑
enum TokenUsageSchedule {
    @MainActor private static var scheduler: NSBackgroundActivityScheduler?

    static func makeScheduler() -> NSBackgroundActivityScheduler {
        let s = NSBackgroundActivityScheduler(identifier: "com.jack.knot.token-usage")
        s.interval = 3600
        s.tolerance = 600
        s.repeats = true
        s.qualityOfService = .utility
        return s
    }

    /// 没装 Claude Code、Codex 就不开
    @MainActor static func start() {
        guard scheduler == nil, AIQuota.toolsInstalled else { return }
        let s = makeScheduler()
        s.schedule { done in
            _ = AIQuota.todayTokens(now: Date())
            done(.finished)
        }
        scheduler = s
    }
}
