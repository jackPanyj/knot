import Darwin
import Foundation
import IOKit.ps

/// 按 App 合并的资源占用（Chrome 的各种 Helper 都算进 Google Chrome）
struct AppUsage: Equatable, Sendable {
    var name: String
    var cpu: Double
    var memory: UInt64
    var memoryDouble: Double { Double(memory) }
}

/// 谁在占 CPU / 内存。用 ps（setuid，能看到 WindowServer 这类系统进程）；内存优先用活动监视器同款的「实际占用」
enum ProcessTop {
    struct Row: Equatable { var pid: Int32; var cpu: Double; var rssKB: Int; var path: String }

    static func parse(_ text: String) -> [Row] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let cpu = Double(parts[1]), let rss = Int(parts[2]) else { return nil }
            return Row(pid: pid, cpu: cpu, rssKB: rss, path: String(parts[3]))
        }
    }

    /// 路径里最外层的 .app 名；不在 App 里的用可执行文件名
    static func appName(_ path: String) -> String {
        if let r = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.range(of: ".app") : nil) {
            return String(path[..<r.lowerBound].split(separator: "/").last ?? "")
        }
        return String(path.split(separator: "/").last ?? Substring(path))
    }

    static func group(_ rows: [Row], footprint: (Int32) -> UInt64?) -> [AppUsage] {
        var by: [String: AppUsage] = [:]
        for r in rows {
            let name = appName(r.path)
            let mem = footprint(r.pid) ?? UInt64(r.rssKB) * 1024
            by[name, default: AppUsage(name: name, cpu: 0, memory: 0)].cpu += r.cpu
            by[name, default: AppUsage(name: name, cpu: 0, memory: 0)].memory += mem
        }
        return Array(by.values)
    }

    static func top(_ apps: [AppUsage], by key: KeyPath<AppUsage, Double>, _ n: Int) -> [AppUsage] {
        Array(apps.sorted { ($0[keyPath: key], $1.name) > ($1[keyPath: key], $0.name) }.prefix(n))
    }

    /// 活动监视器「内存」列：phys_footprint。别的用户（root）的进程读不到，返回 nil
    static func footprint(_ pid: Int32) -> UInt64? {
        var ru = rusage_info_v2()
        let r = withUnsafeMutablePointer(to: &ru) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return r == 0 ? ru.ri_phys_footprint : nil
    }

    /// 跑一次 ps（约 20 毫秒），在后台线程调用
    static func sample() -> [AppUsage] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Axo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return group(parse(String(decoding: data, as: UTF8.self)), footprint: footprint)
    }
}

struct BatteryInfo: Equatable, Sendable {
    var percent: Int
    var charging: Bool
    var onAC: Bool
    /// 充电时 = 充满还要多久；用电池时 = 还能用多久；系统还在估算时为 nil
    var minutesLeft: Int?

    private static func hm(_ m: Int) -> String { "\(m / 60):" + String(format: "%02d", m % 60) }

    var text: String {
        if onAC && !charging { return percent >= 99 ? String(localized: "已充满") : String(localized: "接通电源，未充电") }
        if charging { return minutesLeft.map { $0 > 0 ? String(localized: "充电中 · 还需 \(Self.hm($0))") : String(localized: "充电中") } ?? String(localized: "充电中") }
        return minutesLeft.map { String(localized: "还能用 \(Self.hm($0))") } ?? String(localized: "使用电池")
    }

    var icon: String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    /// 台式机没有电池返回 nil
    static func read() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let t = (charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int
            return BatteryInfo(percent: cur * 100 / max, charging: charging, onAC: onAC, minutesLeft: (t ?? -1) >= 0 ? t : nil)
        }
        return nil
    }
}

struct NetRate: Equatable, Sendable {
    var down: Double
    var up: Double
}

/// 网速：两次读网卡累计字节数的差。只算 en*（Wi-Fi / 有线），不算 VPN 的 utun（不然走代理的流量会算两遍）
struct NetSampler {
    private var last: (rx: UInt64, tx: UInt64, at: Date)?

    static func counts(_ name: String) -> Bool { name.hasPrefix("en") }

    mutating func feed(rx: UInt64, tx: UInt64, at now: Date) -> NetRate? {
        defer { last = (rx, tx, now) }
        guard let last, now.timeIntervalSince(last.at) > 0.5, rx >= last.rx, tx >= last.tx else { return nil }
        let dt = now.timeIntervalSince(last.at)
        return NetRate(down: Double(rx - last.rx) / dt, up: Double(tx - last.tx) / dt)
    }

    /// 各网卡累计收发字节（64 位计数，不会 4GB 回绕）
    static func bytes() -> (rx: UInt64, tx: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return (0, 0) }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return (0, 0) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var off = 0
        while off + MemoryLayout<if_msghdr>.size <= len {
            let (msglen, type, index) = buf.withUnsafeBytes { p -> (Int, Int32, UInt16) in
                let h = p.load(fromByteOffset: off, as: if_msghdr.self)
                return (Int(h.ifm_msglen), Int32(h.ifm_type), h.ifm_index)
            }
            guard msglen > 0 else { break }
            if type == RTM_IFINFO2 {
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                if if_indextoname(UInt32(index), &name) != nil, counts(String(cString: name)) {
                    let h2 = buf.withUnsafeBytes { $0.load(fromByteOffset: off, as: if_msghdr2.self) }
                    rx += h2.ifm_data.ifi_ibytes
                    tx += h2.ifm_data.ifi_obytes
                }
            }
            off += msglen
        }
        return (rx, tx)
    }
}

/// 最近 10 分钟的 CPU（每 15 秒一个点）
struct CPUHistory: Sendable {
    private(set) var values: [Double] = []
    mutating func append(_ v: Double) {
        values.append(v)
        if values.count > 40 { values.removeFirst(values.count - 40) }
    }
}

extension SystemStats {
    static func uptime() -> TimeInterval {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return 0 }
        return Date().timeIntervalSince1970 - Double(tv.tv_sec)
    }
}

extension Formatters {
    static func rate(_ bytesPerSec: Double) -> String {
        bytesPerSec >= 1_000_000 ? String(format: "%.1f MB/s", bytesPerSec / 1_000_000) : "\(Int(bytesPerSec / 1000)) KB/s"
    }

    static func uptime(_ sec: TimeInterval) -> String {
        let m = Int(sec / 60)
        if m >= 1440 { return String(localized: "已运行 \(m / 1440) 天") }
        if m >= 60 { return String(localized: "已运行 \(m / 60) 小时") }
        return String(localized: "已运行 \(m) 分钟")
    }

    /// 1.9 GB / 820 MB
    static func memory(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        return gb >= 1 ? String(format: "%.1f GB", gb) : "\(Int(Double(bytes) / 1_048_576)) MB"
    }
}

/// 点系统卡进详情
enum SystemDetail {
    static func items(_ s: SystemSnapshot) -> [PluginOutput.DetailItem] {
        let pct = { (v: Double) in "\(Int(v.rounded()))%" }
        var items: [PluginOutput.DetailItem] = []
        let avg = s.cpuHistory.isEmpty ? nil : s.cpuHistory.reduce(0, +) / Double(s.cpuHistory.count)
        items.append(.init(title: "CPU", subtitle: String(localized: "\(ProcessInfo.processInfo.activeProcessorCount) 核"), badge: nil, warning: nil,
                           value: s.cpu.map(Formatters.percent) ?? String(localized: "采样中"), tint: nil,
                           stats: [.init(title: String(localized: "现在"), value: s.cpu.map(Formatters.percent) ?? "—", sub: String(localized: "近 \(s.cpuWindowSec) 秒平均")),
                                   .init(title: String(localized: "10 分钟平均"), value: avg.map(Formatters.percent) ?? "—", sub: nil)],
                           table: .init(columns: [String(localized: "应用"), "CPU"], rows: s.topCPU.map { [$0.name, pct($0.cpu)] }),
                           note: String(localized: "CPU 按单核计，多核程序可能超过 100%，和活动监视器一样。")))
        let pressure = s.memory.pressure >= 4 ? String(localized: "严重") : s.memory.pressure >= 2 ? String(localized: "偏高") : String(localized: "正常")
        items.append(.init(title: String(localized: "内存"), subtitle: String(localized: "压力\(pressure)"), badge: nil, warning: s.memory.pressure >= 2 ? String(localized: "内存压力\(pressure)") : nil,
                           value: "\(Formatters.memory(s.memory.used)) / \(Formatters.memory(s.memory.total))", tint: nil,
                           stats: [.init(title: String(localized: "已用"), value: Formatters.memory(s.memory.used), sub: nil),
                                   .init(title: String(localized: "压力"), value: pressure, sub: nil),
                                   .init(title: String(localized: "交换"), value: Formatters.memory(UInt64(s.memory.swapMB * 1_048_576)), sub: nil)],
                           table: .init(columns: [String(localized: "应用"), String(localized: "内存")], rows: s.topMemory.map { [$0.name, Formatters.memory($0.memory)] }),
                           note: nil))
        let usedPct = s.diskTotal > 0 ? Double(s.diskTotal - s.diskFree) / Double(s.diskTotal) : 0
        items.append(.init(title: String(localized: "磁盘"), subtitle: String(localized: "系统盘"), badge: nil, warning: s.diskFree < 30 << 30 ? String(localized: "可用空间不足 30 GB") : nil,
                           value: String(localized: "\(Formatters.memory(UInt64(s.diskFree))) 可用"), tint: nil,
                           stats: [.init(title: String(localized: "可用"), value: Formatters.memory(UInt64(s.diskFree)), sub: nil),
                                   .init(title: String(localized: "总共"), value: Formatters.memory(UInt64(s.diskTotal)), sub: nil),
                                   .init(title: String(localized: "已用"), value: Formatters.percent(usedPct), sub: nil)],
                           table: nil, note: nil))
        if let b = s.battery {
            items.append(.init(title: String(localized: "电池"), subtitle: b.text, badge: nil, warning: b.percent < 20 && !b.onAC ? String(localized: "电量低") : nil,
                               value: "\(b.percent)%", tint: nil,
                               stats: [.init(title: String(localized: "电量"), value: "\(b.percent)%", sub: nil),
                                       .init(title: String(localized: "状态"), value: b.charging ? String(localized: "充电中") : b.onAC ? String(localized: "电源") : String(localized: "电池"), sub: nil)],
                               table: nil, note: b.text))
        }
        items.append(.init(title: String(localized: "网络"), subtitle: String(localized: "Wi-Fi / 有线"), badge: nil, warning: nil,
                           value: s.net.map { "↓ \(Formatters.rate($0.down))" } ?? String(localized: "采样中"), tint: nil,
                           stats: [.init(title: String(localized: "下载"), value: s.net.map { Formatters.rate($0.down) } ?? "—", sub: nil),
                                   .init(title: String(localized: "上传"), value: s.net.map { Formatters.rate($0.up) } ?? "—", sub: nil)],
                           table: nil, note: String(localized: "不含 VPN 虚拟网卡，避免走代理的流量算两遍。")))
        return items
    }
}
