import AppKit
import Darwin

/// 正在跑的一个进程
struct RunningProcess: Equatable, Sendable {
    let pid: pid_t
    /// 启动时间（微秒）：和 PID 一起才认得准，PID 会被后来的进程重复用
    let start: UInt64
    let path: String
    let name: String
    /// 字节，和活动监视器的「内存」一致
    let memory: UInt64
    /// 正在监听的 TCP 端口
    let ports: [UInt16]
    /// node、python 这类：跑的是哪个脚本
    let script: String?
    let directory: String?

    var isProtected: Bool { Self.isProtected(path) }

    /// 系统的进程，不给结束（系统自带的 App 除外，比如计算器、Safari）
    static func isProtected(_ path: String) -> Bool {
        if path.contains("/System/Applications/") { return false }
        return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    /// 命令行程序：不属于哪个 App，也不是系统的
    static func isCommand(_ path: String) -> Bool { appPaths(path).isEmpty && !isProtected(path) }

    /// App 以系统登记的位置（bundle）为准：Chrome 的主进程跑在临时目录的副本里；App 开着时更新过，real 会读不到
    static func path(real: String?, bundle: String?) -> String? {
        guard let bundle else { return real }
        if let real, real.hasPrefix(bundle + "/") { return real }
        let name = real.map { ($0 as NSString).lastPathComponent } ?? ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
        return bundle + "/Contents/MacOS/" + name
    }

    /// 路径上的每一层 .app，从外到里
    var appPaths: [String] { Self.appPaths(path) }

    /// python 真正跑着的可执行文件在一个 Python.app 里：那只是个壳，不算 App。Xcode 自带的那份（/usr/bin/python3）也不算 Xcode 的
    private static let pythonShell = "/Resources/Python.app/Contents/MacOS/Python"

    static func appPaths(_ path: String) -> [String] {
        if path.hasSuffix(pythonShell) {
            if path.contains(".app/Contents/Developer/Library/Frameworks/Python") { return [] }
            return appPaths(String(path.dropLast(pythonShell.count)) + "/")
        }
        var out: [String] = [], from = path.startIndex
        while let r = path.range(of: ".app/", range: from..<path.endIndex) {
            out.append(String(path[..<path.index(before: r.upperBound)]))
            from = r.upperBound
        }
        return out
    }

    /// 命令行程序的名字从启动参数里取：有的可执行文件叫「2.1.357」。登录 shell 前面有「-」，node 会把标题改成「next-server (v15)」
    static func displayName(argument: String, path: String) -> String {
        let first = argument.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        var name = (first as NSString).lastPathComponent
        if name.hasPrefix("-") { name.removeFirst() }
        if name == "Python" { return "python" }   // Python.app 里的可执行文件叫这个
        return name.isEmpty || name == "/" ? (path as NSString).lastPathComponent : name
    }

    /// 每个词都要在名字、脚本名或目录里，而且至少有一个词靠的是脚本或目录（只对上名字的按名字找就行）。
    /// 一个字母的不算；个人目录本身和隐藏目录（.claude 这种）不算，不然几乎谁都对得上
    func matches(words: [String]) -> Bool {
        guard !words.isEmpty, words.allSatisfy({ $0.count > 1 }) else { return false }
        var folder = directory ?? ""
        if folder == NSHomeDirectory() { folder = "" } else if folder.hasPrefix(NSHomeDirectory() + "/") { folder.removeFirst(NSHomeDirectory().count) }
        let places = (folder.split(separator: "/").filter { !$0.hasPrefix(".") }.map(String.init) + [script].compactMap { $0 }).map { $0.lowercased() }
        let title = name.lowercased()
        let placed = words.map { w in places.contains { $0.contains(w) } }
        return placed.contains(true) && zip(words, placed).allSatisfy { $1 || title.contains($0) }
    }

    private static let interpreters = ["node", "python", "ruby", "bun", "deno", "php", "perl", "sh", "bash", "zsh"]

    /// arguments 不含程序名。-c / -e 后面是整段命令，可能带密钥，不显示
    static func script(name: String, arguments: [String]) -> String? {
        let base = name.prefix { $0.isLetter }.lowercased()
        guard interpreters.contains(base) else { return nil }
        for (i, a) in arguments.enumerated() {
            if a == "-m" { return arguments.indices.contains(i + 1) ? arguments[i + 1] : nil }
            if a.hasPrefix("-") {
                if !a.hasPrefix("--"), a.contains("c") || a.contains("e") || a.contains("p") { return nil }
                if ["--eval", "--print"].contains(where: a.hasPrefix) { return nil }
                continue
            }
            return a.contains(where: \.isWhitespace) ? nil : (a as NSString).lastPathComponent
        }
        return nil
    }
}

/// NSWorkspace 里的一个 App（名字是本地化过的）
struct RunningApp: Equatable, Sendable {
    let pid: pid_t
    let name: String
    /// 有 Dock 图标的普通 App
    let regular: Bool
    /// .app 的位置
    var path: String?
}

extension RunningApp {
    init(_ a: NSRunningApplication) {
        self.init(pid: a.processIdentifier, name: a.localizedName ?? "", regular: a.activationPolicy == .regular, path: a.bundleURL?.path)
    }
}

struct ProcessSnapshot: Equatable, Sendable {
    var processes: [RunningProcess]
    var apps: [RunningApp]

    /// 读一遍自己的进程，约 30 毫秒，放后台线程。不含 Knot 自己
    static func read(apps: [RunningApp]) -> ProcessSnapshot {
        ProcessSnapshot(processes: ProcessReader().all(apps: apps), apps: apps)
    }
}

/// 用系统接口读进程信息。两块缓冲区全程复用，不给每个进程新建
final class ProcessReader {
    private var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: 4096)
    private var arguments = [CChar](repeating: 0, count: 1 << 20)   // ARG_MAX

    func all(apps: [RunningApp]) -> [RunningProcess] {
        let bundles = Dictionary(apps.compactMap { a in a.path.map { (a.pid, $0) } }, uniquingKeysWith: { a, _ in a })
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let me = getuid(), own = getpid(), knot = Bundle.main.bundlePath + "/"
        return pids.prefix(max(n, 0)).compactMap { pid in
            guard pid > 1, pid != own, let info = Self.info(pid), info.pbi_uid == me, let path = RunningProcess.path(real: Self.path(pid), bundle: bundles[pid]), !path.hasPrefix(knot) else { return nil }
            let isCommand = RunningProcess.isCommand(path)
            let args = isCommand ? launchArguments(pid) : []
            let name = isCommand ? RunningProcess.displayName(argument: args.first ?? "", path: path) : (path as NSString).lastPathComponent
            return RunningProcess(pid: pid, start: Self.start(info), path: path, name: name, memory: Self.memory(pid), ports: ports(of: pid),
                                  script: RunningProcess.script(name: name, arguments: Array(args.dropFirst())), directory: isCommand ? Self.directory(pid) : nil)
        }
    }

    static func startTime(_ pid: pid_t) -> UInt64? { info(pid).map(start) }

    private static func info(_ pid: pid_t) -> proc_bsdinfo? {
        var b = proc_bsdinfo()
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 ? b : nil
    }

    private static func start(_ b: proc_bsdinfo) -> UInt64 { b.pbi_start_tvsec * 1_000_000 + b.pbi_start_tvusec }

    private static func path(_ pid: pid_t) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: 4096) { buf in
            proc_pidpath(pid, buf.baseAddress, 4096) > 0 ? String(cString: buf.baseAddress!) : nil
        }
    }

    private static func memory(_ pid: pid_t) -> UInt64 {
        var r = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) } }
        return ok == 0 ? r.ri_phys_footprint : 0
    }

    private static func directory(_ pid: pid_t) -> String? {
        var v = proc_vnodepathinfo()
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else { return nil }
        return withUnsafeBytes(of: &v.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }

    func ports(of pid: pid_t) -> [UInt16] {
        let size = MemoryLayout<proc_fdinfo>.stride
        let got = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * size))) / size
        var out: Set<UInt16> = []
        for fd in fds.prefix(max(got, 0)) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var s = socket_fdinfo()
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(MemoryLayout<socket_fdinfo>.size)) > 0,
                  s.psi.soi_kind == Int32(SOCKINFO_TCP), s.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            out.insert(UInt16(truncatingIfNeeded: s.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport).byteSwapped)
        }
        return out.sorted()
    }

    /// 程序名和前几个参数。内存布局：参数个数、可执行文件路径、若干个 0、各个参数
    private func launchArguments(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], len = arguments.count
        guard sysctl(&mib, 3, &arguments, &len, nil, 0) == 0, len > 4 else { return [] }
        let count = arguments.withUnsafeBytes { Int($0.load(as: Int32.self)) }
        var i = 4, out: [String] = []
        while i < len, arguments[i] != 0 { i += 1 }
        while i < len, arguments[i] == 0 { i += 1 }
        while out.count < min(count, 8), i < len {
            let from = i
            while i < len, arguments[i] != 0 { i += 1 }
            out.append(String(decoding: arguments[from..<min(i, from + 1024)].lazy.map(UInt8.init(bitPattern:)), as: UTF8.self))
            i += 1
        }
        return out
    }
}
