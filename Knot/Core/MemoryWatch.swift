import Foundation
import Darwin

/// Knot 自己占的内存（和活动监视器「内存」一栏同一个数），单位 MB
enum MemoryStats {
    static func current() -> (now: Int, peak: Int) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return (0, 0) }
        let now = Int(info.phys_footprint / 1_048_576)
        return (now, max(now, Int(info.ledger_phys_footprint_peak / 1_048_576)))
    }

    /// 32 MB、1.3 GB；读不到（0）就不显示
    static func text(mb: Int) -> String? {
        guard mb > 0 else { return nil }
        if mb < 1024 { return "\(mb) MB" }
        var s = String(format: "%.1f", Double(mb) / 1024)
        if s.hasSuffix(".0") { s.removeLast(2) }
        return s + " GB"
    }
}

/// 内存峰值明显上涨时写一行日志，带上最近做过的操作，方便查是哪个功能涨上去的
final class MemoryWatch: @unchecked Sendable {
    static let shared = MemoryWatch()
    private let lock = NSLock()
    private var entries: [(at: Date, action: String)] = []
    var recent: [String] { lock.lock(); defer { lock.unlock() }; return entries.map(\.action) }
    /// 采样间隔（秒）。越短，日志里的「最近操作」越贴近峰值出现的那一刻
    nonisolated static let sampleInterval: TimeInterval = 5
    /// 日志只列峰值前这么多秒内的操作
    private static let window: TimeInterval = 30
    private var lastLogged = 0
    private var timer: Timer?

    nonisolated static func shouldLog(peak: Int, lastLogged: Int) -> Bool { peak > lastLogged + 100 }

    func note(_ action: String, at date: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        entries.append((date, action))
        if entries.count > 8 { entries.removeFirst(entries.count - 8) }
    }

    /// 要记日志就返回那一行
    func check(now: Int, peak: Int, at date: Date = Date()) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard Self.shouldLog(peak: peak, lastLogged: lastLogged) else { return nil }
        lastLogged = peak
        let near = entries.filter { date.timeIntervalSince($0.at) <= Self.window }.map(\.action)
        let line = "memory peak \(peak) MB, now \(now) MB, recent: \(near.isEmpty ? "-" : near.joined(separator: ", "))"
        entries = []
        return line
    }

    /// 每 5 秒看一次
    @MainActor func start() {
        lastLogged = max(lastLogged, MemoryStats.current().peak)
        let t = Timer(timeInterval: Self.sampleInterval, repeats: true) { [weak self] _ in
            let m = MemoryStats.current()
            if let line = self?.check(now: m.now, peak: m.peak) { knotLog(line, level: "warn") }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
