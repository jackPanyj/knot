import Testing
import Foundation
@testable import Knot

private func tempDir(_ name: String) throws -> URL {
    let d = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("knot-\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

struct AppLogTests {
    @Test func appendsLinesAndRotates() throws {
        let dir = try tempDir("log")
        let log = AppLog(directory: dir, maxBytes: 300)
        log.write("启动 0.2.0", level: "info")
        log.write("截图失败：权限", level: "error")
        log.flush()
        let text = try String(contentsOf: dir.appendingPathComponent("knot.log"), encoding: .utf8)
        #expect(text.contains("[info] 启动 0.2.0"))
        #expect(text.contains("[error] 截图失败：权限"))
        for i in 0..<20 { log.write("line \(i) " + String(repeating: "x", count: 30), level: "info") }
        log.flush()
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("knot.1.log").path))
        let size = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("knot.log").path)[.size] as! Int
        #expect(size <= 300 + 80)
    }
}

struct CrashReportTests {
    @Test func listsKnotReportsNewestFirst() throws {
        let dir = try tempDir("crash")
        let fm = FileManager.default
        for (name, age) in [("Knot-2026-12-14-102220.ips", 300.0), ("Knot-2026-12-14-110637.ips", 10.0), ("Safari-2026.ips", 5.0), ("Knot.diag", 1.0)] {
            let u = dir.appendingPathComponent(name)
            fm.createFile(atPath: u.path, contents: Data("x".utf8))
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: u.path)
        }
        let list = CrashReports.list(in: dir)
        #expect(list.map(\.url.lastPathComponent) == ["Knot-2026-12-14-110637.ips", "Knot-2026-12-14-102220.ips"])
        #expect(CrashReports.newer(than: Date().addingTimeInterval(-60), in: dir).count == 1)
    }

    /// 跑测试时测试进程崩了也会记成 Knot-*.ips（测试宿主就是 Knot.app），这种不算 Knot 崩溃
    @Test func ignoresTestRunCrashes() throws {
        let dir = try tempDir("crash-xctest")
        try (#"{"app_name":"Knot"}"# + "\n" + #"{"usedImages":[{"name":"XCTestCore"}],"threads":[]}"#)
            .write(to: dir.appendingPathComponent("Knot-2026-12-14-203541.ips"), atomically: true, encoding: .utf8)
        try (#"{"app_name":"Knot"}"# + "\n" + #"{"usedImages":[{"name":"AppKit"}],"threads":[]}"#)
            .write(to: dir.appendingPathComponent("Knot-2026-12-14-110423.ips"), atomically: true, encoding: .utf8)
        #expect(CrashReports.list(in: dir).map(\.url.lastPathComponent) == ["Knot-2026-12-14-110423.ips"])
    }

    /// 第一次（没记录过）不弹，只记下最新那份；之后有更新的才弹
    @Test func promptDecision() {
        let t = Date()
        #expect(CrashReports.shouldPrompt(lastSeen: nil, newest: t) == false)
        #expect(CrashReports.shouldPrompt(lastSeen: t, newest: t) == false)
        #expect(CrashReports.shouldPrompt(lastSeen: t, newest: t.addingTimeInterval(5)) == true)
        #expect(CrashReports.shouldPrompt(lastSeen: t, newest: nil) == false)
    }
}

struct FeedbackBundleTests {
    @Test func zipContainsInfoLogAndAnonymizedCrash() throws {
        let logs = try tempDir("fb-logs"), crashes = try tempDir("fb-crash"), out = try tempDir("fb-out")
        try "2026-12-14 [info] 启动\n".write(to: logs.appendingPathComponent("knot.log"), atomically: true, encoding: .utf8)
        try #"{"path":"/Users/alice/Applications/Knot.app","crashed":true}"#
            .write(to: crashes.appendingPathComponent("Knot-2026-12-14-110637.ips"), atomically: true, encoding: .utf8)
        let zip = try FeedbackBundle.make(note: "点截图就退出", includeLogs: true, logDir: logs, crashDir: crashes,
                                          outputDir: out, home: "/Users/alice", now: Date(timeIntervalSince1970: 1_797_000_000))
        #expect(zip.pathExtension == "zip")
        #expect(FileManager.default.fileExists(atPath: zip.path))
        let unzip = try tempDir("fb-unzip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, unzip.path]
        try p.run(); p.waitUntilExit()
        let root = try #require(try FileManager.default.contentsOfDirectory(at: unzip, includingPropertiesForKeys: nil).first)
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: root.path))
        #expect(names.isSuperset(of: ["info.txt", "knot.log", "Knot-2026-12-14-110637.ips"]))
        let info = try String(contentsOf: root.appendingPathComponent("info.txt"), encoding: .utf8)
        #expect(info.contains("点截图就退出") && info.contains("macOS"))
        let crash = try String(contentsOf: root.appendingPathComponent("Knot-2026-12-14-110637.ips"), encoding: .utf8)
        #expect(crash.contains("~/Applications/Knot.app") && !crash.contains("/Users/alice"))
    }

    @Test func withoutLogsOnlyInfo() throws {
        let logs = try tempDir("fb-logs2"), crashes = try tempDir("fb-crash2"), out = try tempDir("fb-out2")
        try "x".write(to: logs.appendingPathComponent("knot.log"), atomically: true, encoding: .utf8)
        let zip = try FeedbackBundle.make(note: "", includeLogs: false, logDir: logs, crashDir: crashes, outputDir: out, home: "/Users/a", now: Date())
        #expect(FileManager.default.fileExists(atPath: zip.path))
    }

    /// GitHub 新建 issue 的链接：标题、正文（说明 + 系统信息）编码进去，太长截断
    @Test func issueURL() throws {
        let u = FeedbackBundle.issueURL(note: "点截图 & 退出", info: "Knot 0.2.0\nmacOS 26.1")
        let s = u.absoluteString
        #expect(s.hasPrefix("https://github.com/jackPanyj/knot/issues/new?"))
        let comps = try #require(URLComponents(url: u, resolvingAgainstBaseURL: false))
        #expect(comps.queryItems?.first { $0.name == "body" }?.value?.contains("点截图 & 退出") == true)
        #expect(FeedbackBundle.issueURL(note: String(repeating: "长", count: 20000), info: "").absoluteString.count < 8000)
    }
}

struct AppLogIsolationTests {
    /// 测试里写的日志不能进用户的 ~/Library/Logs/Knot
    @Test func testsDoNotTouchUserLog() {
        #expect(!AppLog.shared.directory.path.contains("Library/Logs/Knot"))
    }
}
