import Testing
import AppKit
import SwiftUI
@testable import Knot

private func proc(_ pid: pid_t, _ name: String, path: String? = nil, mb: UInt64 = 10, ports: [UInt16] = [], script: String? = nil, cwd: String? = nil) -> RunningProcess {
    RunningProcess(pid: pid, start: UInt64(pid) * 1000, path: path ?? "/opt/homebrew/bin/\(name)", name: name, memory: mb << 20, ports: ports, script: script, directory: cwd)
}

private let chrome = "/Applications/Google Chrome.app"
private let snapshot = ProcessSnapshot(processes: [
    proc(10, "Google Chrome", path: chrome + "/Contents/MacOS/Google Chrome", mb: 500),
    proc(11, "Google Chrome Helper", path: chrome + "/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper", mb: 1500),
    proc(20, "WeChat", path: "/Applications/WeChat.app/Contents/MacOS/WeChat", mb: 800),
    proc(30, "claude", path: "/Users/x/.local/share/claude/versions/2.1", mb: 300, cwd: "/tmp/a"),
    proc(31, "claude", path: "/Users/x/.local/share/claude/versions/2.1", mb: 900, cwd: "/tmp/b"),
    proc(40, "node", mb: 200, ports: [3000, 3001], script: "vite", cwd: NSHomeDirectory() + "/web"),
    proc(50, "ControlCenter", path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", mb: 5000, ports: [5000]),
    proc(60, "Calculator", path: "/System/Applications/Calculator.app/Contents/MacOS/Calculator", mb: 30),
    // 只有小组件扩展在跑，App 本身没开
    proc(70, "WeatherWidget", path: "/System/Applications/Weather.app/Contents/PlugIns/WeatherWidget.appex/Contents/MacOS/WeatherWidget", mb: 40),
    // Xcode 里面的模拟器是单独的 App
    proc(80, "Xcode", path: "/Applications/Xcode.app/Contents/MacOS/Xcode", mb: 700),
    proc(81, "Simulator", path: "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator", mb: 100),
], apps: [RunningApp(pid: 10, name: "Google Chrome", regular: true), RunningApp(pid: 11, name: "Google Chrome Helper", regular: false),
          RunningApp(pid: 20, name: "微信", regular: true), RunningApp(pid: 60, name: "计算器", regular: true),
          RunningApp(pid: 80, name: "Xcode", regular: true), RunningApp(pid: 81, name: "Simulator", regular: true)])

struct KillListTests {
    private func rows(_ filter: String) -> [KillTarget] { KillList.make(filter, in: snapshot).targets }

    @Test func parsesQuery() {
        #expect(KillQuery.parse("kill") == "")
        #expect(KillQuery.parse("Kill Chrome") == "Chrome")
        #expect(KillQuery.parse("结束 微信") == "微信")
        #expect(KillQuery.parse("结束进程") == "")
        #expect(KillQuery.parse("killer") == nil)
        #expect(KillQuery.parse("结束语") == nil)
    }

    /// 同一个 App 合成一行，按总内存从大到小
    @Test func groupsAndSorts() {
        let all = rows("")
        #expect(all.map(\.title) == ["Google Chrome", "claude", "微信", "Xcode", "node", "Simulator", "计算器"])
        #expect(all[0].processes.count == 2 && all[0].memory == 2000 << 20)
        #expect(all[0].mains == [10])
        #expect(Set(all.map(\.id)).count == all.count)
    }

    /// 系统进程不列；只有小组件在跑的 App 不算开着
    @Test func hidesSystem() {
        #expect(rows("control").isEmpty)
        #expect(!rows("").contains { $0.title.contains("Weather") })
        #expect(RunningProcess.isProtected("/usr/libexec/rapportd") && RunningProcess.isProtected("/sbin/launchd"))
        #expect(!RunningProcess.isProtected("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari"))
        #expect(!RunningProcess.isProtected("/bin/zsh"))
    }

    @Test func findsByName() {
        #expect(rows("chrome").first?.title == "Google Chrome")
        #expect(rows("weixin").first?.title == "微信")
        #expect(rows("WeChat").first?.title == "微信")
        #expect(rows("zzzz").isEmpty)
        #expect(rows("rome").first?.title == "Google Chrome")   // 中间的一段也行
        #expect(rows("goch").isEmpty)                            // 跳着字的不算：结束错了比找不到更糟
    }

    /// 输入一组命令行程序的全名就展开，一个一个列出来，能看出哪个是哪个
    @Test func expandsGroup() {
        #expect(rows("clau").map(\.processes.count) == [2])
        let all = rows("claude")
        #expect(all.map(\.processes.count) == [2, 1, 1])
        #expect(all.map(\.isGroup) == [true, false, false])
        #expect(all[1].processes[0].pid == 31)
        #expect(all[1].detail == "/tmp/b · PID 31")
        #expect(Set(all.map(\.id)).count == 3)
    }

    @Test func findsByPort() {
        let r = KillList.make("3000", in: snapshot)
        #expect(r.targets.map(\.title) == ["node"] && r.note == nil)
        #expect(r.targets[0].detail == "vite · ~/web · 端口 3000, 3001 · PID 40")
        #expect(rows(":3001").count == 1)
        #expect(rows("20").first?.title == "微信")           // 也认 PID
    }

    /// 端口被系统占着、或没人用：说清楚，不能什么都不显示
    @Test func explainsPort() {
        let system = KillList.make("5000", in: snapshot)
        #expect(system.targets.isEmpty && system.note?.contains("ControlCenter") == true)
        #expect(KillList.make("9999", in: snapshot).note?.contains("9999") == true)
        #expect(KillList.make("node", in: snapshot).note == nil)
    }

    /// 按名字没找到也要说一句，不然第一行变成「问 AI」，顺手回车就发出去了
    @Test func explainsNotRunning() {
        #expect(KillList.make("safari", in: snapshot).note == "没有正在运行的 safari")
        #expect(KillList.make("", in: ProcessSnapshot(processes: [], apps: [])).note == nil)
    }

    /// 名字从启动参数里取：版本号当文件名的、改过标题的、登录 shell
    @Test func processNames() {
        #expect(RunningProcess.displayName(argument: "claude", path: "/x/versions/2.1.357") == "claude")
        #expect(RunningProcess.displayName(argument: "-zsh", path: "/bin/zsh") == "zsh")
        #expect(RunningProcess.displayName(argument: "next-server (v15.1)", path: "/x/node") == "next-server")
        #expect(RunningProcess.displayName(argument: "/x/bin/python3", path: "/y/Python") == "python3")
        #expect(RunningProcess.displayName(argument: "", path: "/x/foo") == "foo")
    }

    /// 以系统登记的 App 位置为准：Chrome 的主进程跑在临时目录的副本里，Safari 的路径读不到
    @Test func appPathFromBundle() {
        #expect(RunningProcess.path(real: "/private/var/folders/x/code_sign_clone/Google Chrome.app.bundle/Contents/MacOS/Google Chrome", bundle: chrome) == chrome + "/Contents/MacOS/Google Chrome")
        #expect(RunningProcess.path(real: nil, bundle: "/System/Applications/Preview.app") == "/System/Applications/Preview.app/Contents/MacOS/Preview")
        #expect(RunningProcess.path(real: chrome + "/Contents/MacOS/Google Chrome", bundle: chrome) == chrome + "/Contents/MacOS/Google Chrome")
        #expect(RunningProcess.path(real: "/bin/zsh", bundle: nil) == "/bin/zsh")
        #expect(RunningProcess.path(real: nil, bundle: nil) == nil)
    }

    /// 系统随手分的临时端口（49152 以上）不写出来，按端口照样搜得到
    @Test func hidesEphemeralPorts() {
        let p = proc(90, "claude", ports: [61571, 8080])
        #expect(KillTarget(process: p).detail == "端口 8080 · PID 90")
        #expect(KillList.make("61571", in: ProcessSnapshot(processes: [p], apps: [])).targets.count == 1)
    }

    /// -c / -e 后面是整段命令，可能带密钥，不显示
    @Test func scriptNames() {
        #expect(RunningProcess.script(name: "node", arguments: ["--inspect", "/x/node_modules/.bin/vite", "--port"]) == "vite")
        #expect(RunningProcess.script(name: "python3.12", arguments: ["-m", "http.server"]) == "http.server")
        #expect(RunningProcess.script(name: "sh", arguments: ["-c", "TOKEN=abc run"]) == nil)
        #expect(RunningProcess.script(name: "zsh", arguments: ["-lc", "TOKEN=abc run"]) == nil)
        #expect(RunningProcess.script(name: "claude", arguments: ["hello"]) == nil)
    }
}

private let home = NSHomeDirectory()
/// Homebrew 的 Python：真正跑着的可执行文件在一个 Python.app 里
private let brewPython = "/opt/homebrew/Cellar/python@3.14/3.14.6/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python"
private let xcodePython = "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python"
/// 同时开着好几个 worktree 的开发机
private let dev = ProcessSnapshot(processes: [
    proc(100, "node", mb: 70, ports: [5173], script: "vite", cwd: home + "/work/shop/.claude/worktrees/eng-14576"),
    proc(101, "node", mb: 60, script: "playwright-mcp", cwd: home + "/work/shop/.claude/worktrees/eng-14301"),
    proc(102, "claude", mb: 300, cwd: home + "/work/shop/.claude/worktrees/eng-14576"),
    proc(103, "python", path: brewPython, mb: 20, ports: [8000], script: "http.server", cwd: home + "/work/blog"),
    proc(104, "python", path: brewPython, mb: 10, script: "serve.py", cwd: home + "/tools"),
    proc(105, "node", mb: 5, script: "run.mjs", cwd: "/private/tmp/claude-501/x"),
    proc(711, "Finder", path: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"),
    proc(712, "SafariLaunchAgent", path: "/System/Cryptexes/App/usr/libexec/SafariLaunchAgent"),
], apps: [RunningApp(pid: 711, name: "访达", regular: true)])

/// 按脚本名、目录找命令行程序
struct KillSearchTests {
    private func pids(_ filter: String) -> [pid_t] { KillList.make(filter, in: dev).targets.flatMap { $0.processes.map(\.pid) } }
    private func note(_ filter: String) -> String? { KillList.make(filter, in: dev).note }

    @Test func findsByScript() {
        #expect(pids("vite") == [100])
        #expect(pids("HTTP.server") == [103])
    }

    /// 目录名、路径中间的一段都行，占内存多的在前
    @Test func findsByFolder() {
        #expect(pids("eng-14576") == [102, 100])
        #expect(pids("shop") == [102, 100, 101])
    }

    /// 几个词要都对上：名字 + 目录
    @Test func everyWordMustMatch() {
        #expect(pids("node eng-14576") == [100])
        #expect(pids("node nowhere").isEmpty)
    }

    /// 名字正好就是它：不把目录里带这几个字的也拉进来；隐藏目录（.claude）、个人目录本身不算
    @Test func folderMatchesStayOutOfTheWay() {
        #expect(pids("claude") == [102])
        #expect(!pids("claud").contains(100) && !pids("claud").contains(101))
        #expect(pids((home as NSString).lastPathComponent).isEmpty)
        #expect(pids("v").isEmpty)   // 一个字母不搜脚本和目录，太多了
    }

    /// Python 是命令行程序，不是 App：能展开，看得出跑的是哪个脚本
    @Test func pythonIsACommand() {
        #expect(KillList.make("pyth", in: dev).targets.map(\.isGroup) == [true])
        let all = KillList.make("python", in: dev).targets
        #expect(all.map(\.processes.count) == [2, 1, 1])
        #expect(all.last?.detail == "serve.py · ~/tools · PID 104")
    }

    @Test func pythonPaths() {
        #expect(proc(1, "python", path: brewPython).appPaths.isEmpty)
        #expect(proc(1, "python", path: xcodePython).appPaths.isEmpty)   // /usr/bin/python3 跑的是它，不算 Xcode 的
        #expect(proc(1, "python", path: "/Applications/Foo.app/Contents/Frameworks/Python.framework/Versions/3.11/Resources/Python.app/Contents/MacOS/Python").appPaths == ["/Applications/Foo.app"])
        #expect(RunningProcess.isCommand(brewPython) && RunningProcess.isCommand("/bin/zsh"))
        #expect(!RunningProcess.isCommand(chrome + "/Contents/MacOS/Google Chrome") && !RunningProcess.isCommand("/usr/libexec/rapportd"))
        #expect(RunningProcess.displayName(argument: brewPython, path: brewPython) == "python")
    }

    /// 明明开着却说「没有正在运行」会让人糊涂：系统进程和 Knot 自己要说清楚
    @Test func explainsProtected() {
        for q in ["finder", "访达", "fangda"] { #expect(note(q) == "访达 是系统进程，不能在这里结束", "\(q)") }
        #expect(note("safari") == "没有正在运行的 safari")   // 只有后台的帮助进程在跑，不算
        #expect(note("Knot")?.contains("菜单栏") == true)
    }

    /// 端口对上的和 PID 碰巧一样的要分得开
    @Test func tellsPIDFromPort() {
        #expect(KillList.make("8000", in: dev).targets.map(\.matchedPID) == [nil])
        #expect(KillList.make("104", in: dev).targets.map(\.matchedPID) == [104])
        #expect(KillList.make("20", in: snapshot).targets.map(\.matchedPID) == [20])   // App 也一样
        #expect(KillList.make("104", in: dev).targets[0].confirmText(force: false) == "104 是 PID，不是端口；再按一次 ↩ 结束 python")
    }
}

/// 启动器里的 kill 模式
@MainActor
struct KillLauncherTests {
    private final class Log { var loads = 0 }

    private func model(_ log: Log = Log()) -> LauncherViewModel {
        let m = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-kill-\(UUID().uuidString)")!))
        m.loadProcesses = { done in log.loads += 1; done(snapshot) }
        return m
    }

    private func titles(_ m: LauncherViewModel) -> [String] { m.items.compactMap { if case .kill(let t) = $0 { t.title } else { nil } } }

    @Test func listsFirst() {
        let m = model()
        m.query = "kill"
        #expect(titles(m).first == "Google Chrome")
        guard case .kill? = m.items.first else { Issue.record("\(m.items)"); return }
        #expect(!m.items.contains(.command(ToolCommands.kill)))
        m.query = "kill chrome"
        #expect(titles(m).first == "Google Chrome")
        m.query = "chrome"
        #expect(titles(m).isEmpty)
    }

    /// 接着打字不重读；离开再进来才重读
    @Test func readsOncePerVisit() {
        let log = Log(), m = model(log)
        for q in ["kill", "kill c", "kill cl"] { m.query = q }
        #expect(log.loads == 1)
        m.query = "x"; m.query = "kill"
        #expect(log.loads == 2)
        m.reloadProcesses()
        #expect(log.loads == 3)
    }

    @Test func commandIsFindable() {
        let m = model()
        for q in ["结束进程", "强制退出", "force quit"] where KillQuery.parse(q) == nil {
            m.query = q
            #expect(m.items.first == .command(ToolCommands.kill), "\(q)")
        }
    }

    /// 打完 kill 顺手一个回车，不能把最大的应用关了；往下选过、或搜过名字就直接退出
    @Test func bareListAsksFirst() throws {
        let m = model()
        m.query = "kill"
        guard case .kill(let first)? = m.selected else { Issue.record("no row"); return }
        #expect(!m.confirmKill(first, force: false))
        #expect(m.confirmKill(first, force: false))
        m.move(2)
        guard case .kill(let third)? = m.selected else { Issue.record("no row"); return }
        #expect(m.confirmKill(third, force: false))
        m.query = "kill chrome"
        guard case .kill(let found)? = m.selected else { Issue.record("no row"); return }
        #expect(m.confirmKill(found, force: false))
    }

    /// 强制结束、一次结束一组：都要再按一次；换一行、改了字就重新来
    @Test func dangerousAsksTwice() {
        let m = model()
        m.query = "kill claude"
        guard case .kill(let group)? = m.selected else { Issue.record("no row"); return }
        #expect(group.isGroup)
        #expect(!m.confirmKill(group, force: false))
        #expect(!m.confirmKill(group, force: true))       // 换成强制，不能算第二次
        #expect(m.confirmKill(group, force: true))
        #expect(!m.confirmKill(group, force: true))
        m.move(1); m.move(-1)
        #expect(!m.confirmKill(group, force: true))
        m.query = "kill claud"
        #expect(m.pendingKill == nil)
    }

    /// 换了一行或改了字，「再按一次退出 X」的提示要跟着消失，不然会以为还在说新选中的这一行
    @Test func hintGoesWithRow() {
        let m = model()
        for leave in [{ m.move(1) }, { m.query = "kill c" }] {
            m.query = "kill"
            guard case .kill(let t)? = m.selected else { Issue.record("no row"); return }
            #expect(!m.confirmKill(t, force: false))
            m.notice = t.confirmText(force: false)
            leave()
            #expect(m.pendingKill == nil && m.notice == nil)
        }
        m.notice = "别的提示"
        m.move(1)
        #expect(m.notice == "别的提示")
    }

    /// 结束一个之后停在原来的位置，不跳回第一行
    @Test func keepsPlaceAfterReload() {
        let m = model()
        m.query = "kill"
        m.move(2)
        let left = ProcessSnapshot(processes: snapshot.processes.filter { $0.pid != 20 }, apps: snapshot.apps)
        m.loadProcesses = { $0(left) }
        m.reloadProcesses()
        #expect(m.selection == 2)
        #expect(titles(m)[2] == "Xcode")
    }

    @Test func confirmTexts() {
        let all = KillList.make("", in: snapshot).targets
        #expect(all[0].confirmText(force: false) == "再按一次 ↩ 退出 Google Chrome")
        #expect(all[0].confirmText(force: true) == "再按一次 ⌘↩ 强制结束 Google Chrome，没保存的内容会丢")
        #expect(all[1].confirmText(force: false) == "再按一次 ↩ 结束全部 2 个 claude")
    }

    /// 想结束占端口的，却碰巧对上一个 PID：要再按一次
    @Test func pidAsksFirst() {
        let m = model()
        m.query = "kill 20"
        guard case .kill(let t)? = m.selected else { Issue.record("no row"); return }
        #expect(!m.confirmKill(t, force: false))
        #expect(m.confirmKill(t, force: false))
        m.query = "kill 3000"
        guard case .kill(let port)? = m.selected else { Issue.record("no row"); return }
        #expect(m.confirmKill(port, force: false))
    }

    /// 按目录找到好几个：第一行可能是正在干活的 claude，不能顺手一个回车就关了。只找到一个、或自己往下选过就直接来
    @Test func folderMatchAsksFirst() {
        let m = model()
        m.loadProcesses = { $0(dev) }
        m.query = "kill eng-14576"
        guard case .kill(let top)? = m.selected else { Issue.record("no row"); return }
        #expect(top.title == "claude")
        #expect(!m.confirmKill(top, force: false))
        #expect(m.confirmKill(top, force: false))
        m.move(1)
        guard case .kill(let second)? = m.selected else { Issue.record("no row"); return }
        #expect(m.confirmKill(second, force: false))
        m.query = "kill vite"
        guard case .kill(let only)? = m.selected else { Issue.record("no row"); return }
        #expect(m.confirmKill(only, force: false))
    }

    // MARK: 等它退出

    private final class Fake { var gone = false; var shown: [String] = [] }

    /// 不真的结束谁；fake.gone 变成 true 就当它退出了
    private func killer(_ fake: Fake, timeout: Duration = .seconds(5)) -> ProcessKiller {
        var k = ProcessKiller()
        k.quitApp = { _, _ in true }
        k.signal = { _, _ in true }
        k.startTime = { MainActor.assumeIsolated { fake.gone } ? nil : UInt64($0) * 1000 }
        k.windows = { _ in [] }
        k.slow = .milliseconds(30)
        k.timeout = timeout
        return k
    }

    private func wait(_ done: () -> Bool) async { for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) } }

    private func start(_ m: LauncherViewModel, _ fake: Fake, timeout: Duration = .seconds(5)) async throws -> (KillTarget, Task<Void, Never>) {
        m.query = "kill 微信"
        guard case .kill(let t)? = m.selected else { throw CancellationError() }
        let k = killer(fake, timeout: timeout)
        let task = Task { await m.end(t, force: false, with: k) { fake.shown.append($0) } }
        await wait { m.waitingIDs.contains(t.id) }
        return (t, task)
    }

    /// 退得慢的：不挡着别的操作，那一行说还在退出；退掉了列表自己刷新，不用提示
    @Test func slowQuitKeepsWatching() async throws {
        let log = Log(), m = model(log), fake = Fake()
        let (t, task) = try await start(m, fake)
        #expect(m.waitingIDs == [t.id] && m.endingID == nil)
        let loads = log.loads
        fake.gone = true
        await task.value
        #expect(m.waitingIDs.isEmpty && log.loads == loads + 1 && fake.shown.isEmpty)
    }

    /// 一直不退：如实说没有退出，不猜原因
    @Test func neverQuitsSaysSo() async throws {
        let m = model(), fake = Fake()
        let (_, task) = try await start(m, fake, timeout: .milliseconds(200))
        await task.value
        #expect(fake.shown == ["微信 没有退出；⌘↩ 强制结束"])
        #expect(m.waitingIDs.isEmpty)
    }

    /// 已经在干别的了：不拿旧的结果打扰，也不盖掉「再按一次」
    @Test func staleResultIsQuiet() async throws {
        let m = model(), fake = Fake()
        let (_, left) = try await start(m, fake, timeout: .milliseconds(200))
        m.query = "safari"
        await left.value
        #expect(fake.shown.isEmpty)

        let (t, task) = try await start(m, fake, timeout: .milliseconds(200))
        #expect(!m.confirmKill(t, force: true))
        await task.value
        #expect(fake.shown.isEmpty && m.pendingKill != nil)
    }
}

/// 真的结束进程（只结束测试自己起的 sleep / sh）
@MainActor
struct ProcessKillerTests {
    private func spawn(_ path: String, _ args: [String]) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        return p
    }

    private func target(_ p: Process) throws -> KillTarget {
        let s = ProcessSnapshot.read(apps: [])
        let found = try #require(s.processes.first { $0.pid == p.processIdentifier })
        return KillTarget(process: found)
    }

    /// 读到的东西对不对：名字、目录、内存、启动时间
    @Test func readsRealProcess() throws {
        let p = try spawn("/bin/sleep", ["30"])
        defer { p.terminate() }
        let t = try target(p)
        #expect(t.title == "sleep")
        #expect(t.memory > 0)
        #expect(t.processes[0].directory != nil)
        #expect(!ProcessSnapshot.read(apps: []).processes.contains { $0.pid == getpid() })
    }

    /// 这台机器上每个开着的普通 App 都要列出来，并且认得出主进程（不然退出会变成给它的所有进程发信号）
    @Test func everyOpenAppHasMain() {
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && $0.bundleURL != nil }
        let s = ProcessSnapshot.read(apps: NSWorkspace.shared.runningApplications.map(RunningApp.init))
        let mains = Set(KillList.groups(in: s).flatMap(\.mains))
        // 系统会悄悄关掉没有窗口的 App，却还登记成开着：进程已经没了的不算
        for a in open where ProcessReader.startTime(a.processIdentifier) != nil && a.bundleURL?.path != Bundle.main.bundlePath && a.bundleURL?.lastPathComponent != "Python.app" && !RunningProcess.isProtected(a.bundleURL!.path + "/") {
            #expect(mains.contains(a.processIdentifier), "\(a.localizedName ?? "?")")
        }
    }

    @Test func readsListeningPort() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) } }
        listen(fd, 1)
        _ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        #expect(ProcessReader().ports(of: getpid()).contains(a.sin_port.byteSwapped))
    }

    @Test func endsProcess() async throws {
        let p = try spawn("/bin/sleep", ["30"])
        #expect(await ProcessKiller().end(try target(p), force: false) == .ended)
        p.waitUntilExit()
        #expect(p.terminationStatus == SIGTERM)
    }

    /// 不理会正常退出的：如实说还在运行，强制才结束
    @Test func stubbornNeedsForce() async throws {
        let p = try spawn("/bin/sh", ["-c", "trap '' TERM; while :; do sleep 0.05; done"])
        try await Task.sleep(for: .milliseconds(200))
        var killer = ProcessKiller()
        killer.timeout = .milliseconds(300)
        let t = try target(p)
        #expect(await killer.end(t, force: false) == .stillRunning)
        killer.timeout = .seconds(2)
        #expect(await killer.end(t, force: true) == .ended)
        p.waitUntilExit()
        #expect(p.terminationStatus == SIGKILL)
    }

    /// PID 已经换了主人（启动时间不一样）：不能动它
    @Test func reusedPIDIsLeftAlone() async throws {
        let p = try spawn("/bin/sleep", ["30"])
        defer { p.terminate() }
        let real = try target(p).processes[0]
        let old = RunningProcess(pid: real.pid, start: real.start - 1, path: real.path, name: real.name, memory: 0, ports: [], script: nil, directory: nil)
        #expect(await ProcessKiller().end(KillTarget(process: old), force: true) == .ended)
        try await Task.sleep(for: .milliseconds(100))
        #expect(p.isRunning)
    }

    /// App 只找主进程，走系统的退出，不给它发信号
    @Test func appsQuitProperly() async {
        var asked: [(pid_t, Bool)] = [], signalled = 0
        var killer = ProcessKiller()
        killer.timeout = .milliseconds(100)
        killer.quitApp = { asked.append(($0, $1)); return true }
        killer.signal = { _, _ in signalled += 1; return true }
        killer.startTime = { UInt64($0) * 1000 }
        let t = KillList.make("chrome", in: snapshot).targets[0]
        #expect(await killer.end(t, force: false) == .stillRunning)
        #expect(asked.map(\.0) == [10] && asked.map(\.1) == [false] && signalled == 0)
    }

    /// 弹出了新窗口才说可能在等保存；没有就是没退出
    @Test func onlyBlamesSavingWhenAWindowAppears() async {
        var killer = ProcessKiller()
        killer.slow = .milliseconds(20)
        killer.timeout = .milliseconds(200)
        killer.quitApp = { _, _ in true }
        killer.startTime = { UInt64($0) * 1000 }
        let t = KillList.make("chrome", in: snapshot).targets[0]
        killer.windows = { _ in [1, 2] }
        #expect(await killer.end(t, force: false) == .stillRunning)
        var looks = 0
        killer.windows = { _ in looks += 1; return looks == 1 ? [1, 2] : [1, 2, 3] }
        #expect(await killer.end(t, force: false) == .waitingForUser)
        #expect(t.text(for: .waitingForUser) == "Google Chrome 弹出了窗口，可能在等你保存")
    }

    /// 真的能看到新开的窗口（放在屏幕外面，不抢焦点）
    @Test func seesNewWindow() async {
        let look = ProcessKiller().windows, before = look([getpid()])
        let w = NSPanel(contentRect: NSRect(x: -9000, y: -9000, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.orderFrontRegardless()
        defer { w.close() }
        for _ in 0..<50 where !look([getpid()]).contains(CGWindowID(w.windowNumber)) { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(look([getpid()]).subtracting(before).contains(CGWindowID(w.windowNumber)))
        #expect(!look([1]).contains(CGWindowID(w.windowNumber)))
    }
}
