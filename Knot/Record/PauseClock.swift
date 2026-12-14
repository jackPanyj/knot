import CoreMedia

/// 录屏暂停的时间轴：暂停期间的帧丢掉，继续之后的时间扣掉已经暂停过的时长（视频里不会有一段静止画面）
struct PauseClock: Sendable {
    private var pausedAt: CMTime?
    private var pauses: [CMTimeRange] = []

    var isPaused: Bool { pausedAt != nil }

    mutating func pause(at t: CMTime) {
        guard pausedAt == nil else { return }
        pausedAt = t
    }

    mutating func resume(at t: CMTime) {
        guard let p = pausedAt else { return }
        if t > p { pauses.append(CMTimeRange(start: p, end: t)) }
        pausedAt = nil
    }

    /// 在 t 之前已经结束的暂停一共多久
    private func paused(before t: CMTime) -> CMTime {
        pauses.filter { $0.end <= t }.reduce(.zero) { $0 + $1.duration }
    }

    /// 原始时间 → 写进视频的时间；暂停中（或落在暂停区间里的迟到帧）返回 nil
    func map(_ t: CMTime) -> CMTime? {
        if let p = pausedAt, t >= p { return nil }
        if pauses.contains(where: { $0.containsTime(t) }) { return nil }
        return t - paused(before: t)
    }

    /// 停止时最后一帧补到哪：正暂停着就补到暂停那一刻
    func mapEnd(_ end: CMTime) -> CMTime {
        let e = pausedAt ?? end
        return e - paused(before: e)
    }

    /// 已经录了多久（不算暂停）
    func elapsed(since start: CMTime, now: CMTime) -> CMTime {
        let e = pausedAt ?? now
        return e - start - paused(before: e)
    }
}
