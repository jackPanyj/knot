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
}

/// 内存峰值明显上涨时写一行日志，带上最近做过的操作，方便查是哪个功能涨上去的
final class MemoryWatch: @unchecked Sendable {
    static let shared = MemoryWatch()
    private let lock = NSLock()
    private(set) var recent: [String] = []
    private var lastLogged = 0
    private var timer: Timer?

    nonisolated static func shouldLog(peak: Int, lastLogged: Int) -> Bool { peak > lastLogged + 100 }

    func note(_ action: String) {
        lock.lock(); defer { lock.unlock() }
        recent.append(action)
        if recent.count > 8 { recent.removeFirst(recent.count - 8) }
    }

    /// 要记日志就返回那一行
    func check(now: Int, peak: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard Self.shouldLog(peak: peak, lastLogged: lastLogged) else { return nil }
        lastLogged = peak
        let line = "memory peak \(peak) MB, now \(now) MB, recent: \(recent.isEmpty ? "-" : recent.joined(separator: ", "))"
        recent = []
        return line
    }

    /// 每分钟看一次
    @MainActor func start() {
        lastLogged = max(lastLogged, MemoryStats.current().peak)
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            let m = MemoryStats.current()
            if let line = self?.check(now: m.now, peak: m.peak) { knotLog(line, level: "warn") }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
