import Foundation

/// 启动器里每个 App 的打开次数和最近一次时间，用来排序
struct UsageStore {
    private let defaults: UserDefaults
    private var data: [String: [Double]] // id → [次数, 最近时间]
    private static let key = "launcherUsage"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        data = defaults.dictionary(forKey: Self.key) as? [String: [Double]] ?? [:]
    }

    mutating func record(_ id: String, at date: Date) {
        let count = (data[id]?.first ?? 0) + 1
        data[id] = [count, date.timeIntervalSince1970]
        defaults.set(data, forKey: Self.key)
    }

    /// 次数 × 10（最多 200），24 小时内用过再 +100
    func boost(_ id: String, now: Date) -> Int {
        guard let v = data[id], v.count == 2 else { return 0 }
        let recent = now.timeIntervalSince1970 - v[1] < 86_400 ? 100 : 0
        return min(Int(v[0]) * 10, 200) + recent
    }
}
