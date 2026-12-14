import Darwin
import Foundation

struct CPUTicks: Equatable, Sendable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

/// CPU 平均占用：两次读数之间的忙碌比例。间隔太短沿用上次结果，免得一瞬间的高峰（比如刚打开启动器）被当成常态
struct CPUSampler {
    private var base: (time: Date, ticks: [CPUTicks])?
    private var last: (usage: Double, windowSec: Int)?

    static func usage(from a: [CPUTicks], to b: [CPUTicks]) -> Double {
        var busy: Double = 0
        var total: Double = 0
        for (x, y) in zip(a, b) {
            let u = Double(y.user &- x.user) + Double(y.system &- x.system) + Double(y.nice &- x.nice)
            busy += u
            total += u + Double(y.idle &- x.idle)
        }
        return total > 0 ? busy / total : 0
    }

    /// minWindow 秒内沿用上次；超过 10 分钟的基准太旧，丢掉重来
    mutating func read(now: Date, ticks: [CPUTicks], minWindow: TimeInterval = 30) -> (usage: Double?, windowSec: Int) {
        guard let base else {
            self.base = (now, ticks)
            return (last?.usage, last?.windowSec ?? 0)
        }
        let elapsed = now.timeIntervalSince(base.time)
        if elapsed > 600 {
            self.base = (now, ticks)
            last = nil
            return (nil, 0)
        }
        if elapsed < minWindow { return (last?.usage, last?.windowSec ?? 0) }
        let u = Self.usage(from: base.ticks, to: ticks)
        last = (u, Int(elapsed.rounded()))
        self.base = (now, ticks)
        return (u, Int(elapsed.rounded()))
    }
}

struct MemoryInfo: Equatable, Sendable {
    var used: UInt64
    var total: UInt64
    /// 1 正常，2 警告，4 严重
    var pressure: Int
    var swapMB: Double
}

enum SystemStats {
    static func disk() -> (free: Int64, total: Int64) {
        var s = statfs()
        guard statfs("/System/Volumes/Data", &s) == 0 else { return (0, 0) }
        let bs = Int64(s.f_bsize)
        return (Int64(s.f_bavail) * bs, Int64(s.f_blocks) * bs)
    }

    /// 和活动监视器「已使用内存」一致：App 内存（匿名页 − 可清除）+ 联动 + 压缩
    static func usedMemory(anonymous: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, pageSize: UInt64) -> UInt64 {
        (anonymous - min(purgeable, anonymous) + wired + compressed) * pageSize
    }

    static func memory() -> MemoryInfo {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let used = kr == KERN_SUCCESS
            ? usedMemory(anonymous: UInt64(stats.internal_page_count), purgeable: UInt64(stats.purgeable_count),
                         wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count), pageSize: UInt64(pageSize))
            : 0
        var total: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &total, &size, nil, 0)
        var pressure: Int32 = 0
        size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0)
        var swap = xsw_usage()
        size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        return MemoryInfo(used: used, total: total, pressure: Int(pressure), swapMB: Double(swap.xsu_used) / 1_048_576)
    }

    static func cpuTicks() -> [CPUTicks] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        return (0..<Int(count)).map { i in
            let b = i * Int(CPU_STATE_MAX)
            return CPUTicks(user: UInt32(bitPattern: info[b + Int(CPU_STATE_USER)]), system: UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)]),
                            idle: UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)]), nice: UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)]))
        }
    }
}
