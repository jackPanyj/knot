import AppKit

/// 「kill」「kill 名字」「kill 端口」；也认「结束」「结束进程」
enum KillQuery {
    /// 返回后面的筛选词，单独一个 kill 是空字符串；不是结束进程返回 nil
    static func parse(_ query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["kill", "结束进程", "结束"] {
            if q.lowercased() == prefix { return "" }
            if q.lowercased().hasPrefix(prefix + " ") { return q.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces) }
        }
        return nil
    }
}

/// 启动器里的一行：一个 App、一组同名的命令行程序，或者单独一个进程
struct KillTarget: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    /// 有就显示 App 图标
    let appPath: String?
    /// App 的主进程：退出走系统的退出事件，不直接发信号
    let mains: [pid_t]
    let processes: [RunningProcess]
    /// 输入的数字没有对上端口，只是碰巧和它的 PID 一样
    var matchedPID: pid_t?
    /// 按脚本名、目录找到的，不是按名字
    var byPlace = false

    var memory: UInt64 { processes.reduce(0) { $0 + $1.memory } }
    /// 一组同名的命令行程序：可以展开
    var isGroup: Bool { appPath == nil && processes.count > 1 }
    var isApp: Bool { !mains.isEmpty }

    init(id: String, title: String, detail: String, appPath: String?, mains: [pid_t], processes: [RunningProcess]) {
        self.id = id; self.title = title; self.detail = detail; self.appPath = appPath; self.mains = mains; self.processes = processes
    }

    /// 单独一个进程
    init(process p: RunningProcess, appName: String? = nil) {
        var parts = [appName, p.script].compactMap { $0 }
        if let d = p.directory, d != "/" { parts.append((d as NSString).abbreviatingWithTildeInPath) }
        // 49152 以上是系统随手分的临时端口，写出来没用
        let ports = p.ports.filter { $0 < 49152 }
        if !ports.isEmpty { parts.append(String(localized: "端口 \(ports.prefix(4).map(String.init).joined(separator: ", "))")) }
        parts.append("PID \(p.pid)")
        self.init(id: "pid:\(p.pid)", title: p.name, detail: parts.joined(separator: " · "), appPath: nil, mains: [], processes: [p])
    }

    /// 要按第二次时的提示
    func confirmText(force: Bool) -> String {
        if force { return String(localized: "再按一次 ⌘↩ 强制结束 \(title)，没保存的内容会丢") }
        if let pid = matchedPID.map(String.init) {
            return isApp ? String(localized: "\(pid) 是 PID，不是端口；再按一次 ↩ 退出 \(title)") : String(localized: "\(pid) 是 PID，不是端口；再按一次 ↩ 结束 \(title)")
        }
        if !isApp, processes.count > 1 { return String(localized: "再按一次 ↩ 结束全部 \(processes.count) 个 \(title)") }
        return String(localized: "再按一次 ↩ 退出 \(title)")
    }

    /// 没能结束时的提示；结束了不用说，那一行会消失
    func text(for outcome: ProcessKiller.Outcome) -> String? {
        switch outcome {
        case .ended: nil
        case .stillRunning: isApp ? String(localized: "\(title) 没有退出；⌘↩ 强制结束") : String(localized: "\(title) 还在运行；⌘↩ 强制结束")
        case .waitingForUser: String(localized: "\(title) 弹出了窗口，可能在等你保存")
        case .failed: String(localized: "没有权限结束 \(title)")
        }
    }
}

enum KillList {
    /// 只输入 kill 时最多列这么多
    private static let maxAll = 30, maxFound = 12, maxExpanded = 60

    /// note：没有能结束的，但要说明一句（端口被系统占着、没找到）
    static func make(_ filter: String, in s: ProcessSnapshot) -> (targets: [KillTarget], note: String?) {
        let groups = groups(in: s)
        let number = filter.hasPrefix(":") ? String(filter.dropFirst()) : filter
        if !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }) { return byNumber(number, groups: groups, in: s) }
        guard !filter.isEmpty else { return (Array(groups.sorted { $0.memory > $1.memory }.prefix(maxAll)), nil) }

        let f = filter.lowercased()
        let found = groups.compactMap { g -> (KillTarget, Int)? in
            let file = g.appPath.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? g.title
            let keys = AppEntry.keys(name: g.title, fileName: file)
            // 跳着字也算的模糊匹配不要：结束错了比找不到更糟
            guard let score = AppEntry.bestScore(query: filter, keys: keys), score > 300 || keys.contains(where: { $0.lowercased().contains(f) }) else { return nil }
            return (g, score)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.memory > $1.0.memory }
        .prefix(maxFound).map(\.0)
        // 输入了全名：一个一个列在下面，不再按目录找
        if found.contains(where: { $0.title.lowercased() == f }) {
            return (found.flatMap { g in
                guard g.isGroup, g.title.lowercased() == f else { return [g] }
                return [g] + g.processes.sorted { $0.memory > $1.memory }.prefix(maxExpanded).map { KillTarget(process: $0) }
            }, nil)
        }
        // 脚本名、目录对得上的命令行程序排在后面
        let words = f.split(whereSeparator: \.isWhitespace).map(String.init)
        let placed = s.processes.filter { RunningProcess.isCommand($0.path) && $0.matches(words: words) }
            .sorted { $0.memory > $1.memory }.prefix(maxAll).map { p in var t = KillTarget(process: p); t.byPlace = true; return t }
            .filter { t in !found.contains { $0.id == t.id } }
        guard found.isEmpty, placed.isEmpty else { return (found + placed, nil) }
        return ([], notFound(filter, in: s))
    }

    /// 一个都没有时说清楚：Knot 自己、系统进程开着也不列，别说成没在运行
    private static func notFound(_ filter: String, in s: ProcessSnapshot) -> String {
        let f = filter.lowercased()
        if f == "knot" { return String(localized: "要退出 Knot，点菜单栏图标，选「退出 Knot」") }
        // 要全名对上：safari 不能算成后台的 SafariLaunchAgent
        for p in s.processes where p.isProtected {
            let title = s.apps.first { $0.pid == p.pid && !$0.name.isEmpty }?.name ?? p.name
            if AppEntry.keys(name: title, fileName: p.name).contains(where: { $0.lowercased() == f }) { return String(localized: "\(title) 是系统进程，不能在这里结束") }
        }
        return String(localized: "没有正在运行的 \(filter)")
    }

    private static func byNumber(_ number: String, groups: [KillTarget], in s: ProcessSnapshot) -> ([KillTarget], String?) {
        let port = UInt16(number), pid = pid_t(number)
        let holders = s.processes.filter { p in port.map(p.ports.contains) ?? false }
        let picked = holders.filter { !$0.isProtected } + s.processes.filter { $0.pid == pid && !$0.isProtected }
        var out: [KillTarget] = []
        for p in picked {
            // 占着端口的就是 App 的主进程：退出 App；是它下面的子进程：只结束这一个
            let app = groups.first { $0.appPath != nil && $0.processes.contains(p) }
            var t = app.flatMap { $0.mains.contains(p.pid) ? $0 : nil } ?? KillTarget(process: p, appName: app?.title)
            if !holders.contains(p) { t.matchedPID = p.pid }
            if !out.contains(where: { $0.id == t.id }) { out.append(t) }
        }
        guard out.isEmpty else { return (out, nil) }
        if let p = holders.first { return ([], String(localized: "\(number) 端口被系统的 \(p.name) 占着，不能在这里结束")) }
        return ([], String(localized: "没找到占用 \(number) 端口的程序，也可能是系统程序在用"))
    }

    /// App 按最外层的 .app 归组（里面的帮助进程算它的）；嵌在别的 App 里、自己又有 Dock 图标的单独算（Xcode 里的模拟器）。命令行程序按名字归组
    static func groups(in s: ProcessSnapshot) -> [KillTarget] {
        let byPID = Dictionary(s.processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let regular = Set(s.apps.filter(\.regular).compactMap { byPID[$0.pid]?.appPaths.last })
        var apps: [String: [RunningProcess]] = [:], commands: [String: [RunningProcess]] = [:]
        for p in s.processes where !p.isProtected {
            let paths = p.appPaths
            if let path = paths.last(where: regular.contains) ?? paths.first { apps[path, default: []].append(p) } else { commands[p.name, default: []].append(p) }
        }
        var out: [KillTarget] = []
        for (path, all) in apps {
            let pids = Set(all.map(\.pid))
            let mains = s.apps.filter { pids.contains($0.pid) && byPID[$0.pid]?.appPaths.last == path }
            // App 没开、只有小组件之类的扩展在跑：系统管着，不算
            let processes = mains.isEmpty ? all.filter { !$0.path.contains(".appex/") } : all
            guard !processes.isEmpty else { continue }
            let title = mains.first?.name ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            out.append(KillTarget(id: "app:" + path, title: title, detail: processes.count > 1 ? String(localized: "\(processes.count) 个进程") : "",
                                  appPath: path, mains: mains.map(\.pid), processes: processes))
        }
        for (name, processes) in commands {
            out.append(processes.count == 1 ? KillTarget(process: processes[0])
                : KillTarget(id: "cmd:" + name, title: name, detail: String(localized: "\(processes.count) 个进程"), appPath: nil, mains: [], processes: processes))
        }
        return out
    }
}

/// 结束进程，并等它真的没了
struct ProcessKiller {
    enum Outcome { case ended, stillRunning, waitingForUser, failed }

    /// 发信号；进程已经没了也算成功
    var signal: (pid_t, Int32) -> Bool = { kill($0, $1) == 0 || errno == ESRCH }
    var quitApp: @MainActor (pid_t, _ force: Bool) -> Bool = { pid, force in
        guard let app = NSRunningApplication(processIdentifier: pid) else { return true }
        return force ? app.forceTerminate() : app.terminate()
    }
    var startTime: (pid_t) -> UInt64? = ProcessReader.startTime
    /// 这些进程开着的窗口（不要录屏权限）。太矮太窄的是菜单栏、提示条，不算
    var windows: @MainActor ([pid_t]) -> Set<CGWindowID> = { pids in
        autoreleasepool {
            let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
            return Set(all.compactMap { w in
                guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid), let id = w[kCGWindowNumber as String] as? CGWindowID,
                      let b = w[kCGWindowBounds as String] as? [String: Double], b["Width"] ?? 0 >= 100, b["Height"] ?? 0 >= 60 else { return nil }
                return id
            })
        }
    }
    /// 过了这么久还没退，先告诉界面一声
    var slow: Duration = .seconds(2)
    var timeout: Duration = .seconds(10)

    @MainActor func end(_ t: KillTarget, force: Bool, onSlow: () -> Void = {}) async -> Outcome {
        // PID 已经被别的进程用了（启动时间对不上）就不碰
        func alive() -> [RunningProcess] { t.processes.filter { (t.isApp ? t.mains.contains($0.pid) : true) && startTime($0.pid) == $0.start } }
        let before = t.isApp && !force ? windows(t.mains) : nil
        var refused = false, slowed = false
        for p in alive() where !(t.isApp ? quitApp(p.pid, force) : signal(p.pid, force ? SIGKILL : SIGTERM)) { refused = true }
        let started = ContinuousClock.now
        while !alive().isEmpty {
            let waited = ContinuousClock.now - started
            if refused { return .failed }
            if waited >= slow {
                // 多出来一个窗口：八成是在问要不要保存
                if let before, !windows(t.mains).isSubset(of: before) { return .waitingForUser }
                if !slowed { slowed = true; onSlow() }
            }
            if waited >= timeout { return .stillRunning }
            try? await Task.sleep(for: .milliseconds(slowed ? 200 : 50))
        }
        return .ended
    }
}
