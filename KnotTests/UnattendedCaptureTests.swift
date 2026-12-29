import Testing
import Foundation
@testable import Knot

/// `knot capture --full`、`knot record --full --duration N`：不用人框选，整屏截图、录屏（远程、脚本用）
struct UnattendedCLITests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-unattended-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.resolvingSymlinksInPath()
    }

    private func run(_ args: [String], cwd: URL, mailbox: UnattendedCapture.Mailbox, open: @escaping (URL) -> Bool) async -> (code: Int32, out: String, err: String) {
        var out = "", err = ""
        let code = await KnotCLI.run(args, cwd: cwd, out: { out += $0 + "\n" }, err: { err += $0 + "\n" }, open: open,
                                     mailbox: mailbox, patience: .init(poll: .milliseconds(5), grace: .milliseconds(80)))
        return (code, out, err)
    }

    /// 扮演正在运行的 Knot：收下请求，写好文件，回话
    private func app(_ mailbox: UnattendedCapture.Mailbox, content: String = "IMG", seen: @escaping (UnattendedCapture.Request) -> Void = { _ in }) -> (URL) -> Bool {
        { url in
            guard case .unattended(let id)? = KnotURL.action(url), let r = mailbox.take(id) else { return false }
            seen(r)
            try? Data(content.utf8).write(to: mailbox.output(for: r))
            mailbox.reply(.init(ok: true), to: id)
            return true
        }
    }

    // MARK: 解析

    @Test func parsesFullOptions() throws {
        let cwd = URL(fileURLWithPath: "/tmp")
        let shot = try KnotCLI.parse(["capture", "--full", "-o", "a.png"], cwd: cwd)
        #expect(shot.full && shot.duration == nil && shot.output?.path == "/tmp/a.png")
        let rec = try KnotCLI.parse(["record", "--full", "--duration", "10"], cwd: cwd)
        #expect(rec.full && rec.duration == 10)
        #expect(try KnotCLI.parse(["capture"], cwd: cwd).full == false, "不带 --full 还是弹框选")
    }

    @Test(arguments: [
        ["record", "--full"],                              // 没人按停止，必须说录多久
        ["record", "--duration", "5"],                     // 框选录屏由人停
        ["record", "--full", "--duration", "0"],
        ["record", "--full", "--duration", "3601"],
        ["capture", "--full", "--duration", "5"],
        ["capture", "-o", "a.png"],                        // 框选截图存哪由设置决定，-o 不起作用，要说出来
        ["gif", "a.mp4", "--full"],
    ])
    func rejectsWrongCombinations(_ args: [String]) {
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(args, cwd: URL(fileURLWithPath: "/tmp")) }
    }

    // MARK: 命令行这一头

    @Test func captureGoesToRequestedPath() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        var request: UnattendedCapture.Request?
        let r = await run(["capture", "--full", "-o", "shots/a.png"], cwd: dir, mailbox: box, open: app(box) { request = $0 })
        #expect(r.code == 0, "\(r.err)")
        #expect(request?.kind == .capture)
        let dest = dir.appendingPathComponent("shots/a.png")
        #expect(r.out == dest.path + "\n")
        #expect(try String(contentsOf: dest, encoding: .utf8) == "IMG")
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.directory.path).isEmpty, "中转的文件都要清掉")
    }

    @Test func withoutOutputSavesInCurrentFolder() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        let r = await run(["capture", "--full"], cwd: dir, mailbox: box, open: app(box))
        #expect(r.code == 0, "\(r.err)")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0 != "box" }
        #expect(names.count == 1 && names[0].hasPrefix("截图 ") && names[0].hasSuffix(".png"), "\(names)")
    }

    @Test func recordPassesDurationAndPrintsJSON() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        var request: UnattendedCapture.Request?
        let r = await run(["record", "--full", "--duration", "7", "-o", "v.mp4", "--json"], cwd: dir, mailbox: box, open: app(box) { request = $0 })
        #expect(r.code == 0, "\(r.err)")
        #expect(request?.kind == .record && request?.seconds == 7)
        let obj = try #require(try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [String: Any])
        #expect(obj["status"] as? String == "done")
        #expect(obj["output"] as? String == dir.appendingPathComponent("v.mp4").path)
    }

    @Test func passesOnRefusal() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        let r = await run(["capture", "--full", "-o", "a.png"], cwd: dir, mailbox: box) { url in
            guard case .unattended(let id)? = KnotURL.action(url), box.take(id) != nil else { return false }
            box.reply(.init(ok: false, message: "没打开开关"), to: id)
            return true
        }
        #expect(r.code == 1)
        #expect(r.err.contains("没打开开关"))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.png").path))
    }

    /// Knot 版本旧或卡住：到点报错，并收回请求，免得它过后才想起来截
    @Test func givesUpAndWithdrawsRequest() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        var id: String?
        let r = await run(["capture", "--full"], cwd: dir, mailbox: box) { url in
            if case .unattended(let i)? = KnotURL.action(url) { id = i }
            return true
        }
        #expect(r.code == 1)
        #expect(r.err.contains("没有回应"))
        #expect(box.take(try #require(id)) == nil)
    }

    @Test func knotNotOpening() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        let r = await run(["capture", "--full"], cwd: dir, mailbox: box) { _ in false }
        #expect(r.code == 1)
        #expect(r.err.contains("没能打开 Knot"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.directory.path).isEmpty)
    }

    @Test func plainCaptureStillInteractive() async throws {
        let dir = try tempDir(), box = UnattendedCapture.Mailbox(directory: dir.appendingPathComponent("box"))
        var opened: [URL] = []
        let r = await run(["capture"], cwd: dir, mailbox: box) { opened.append($0); return true }
        #expect(r.code == 0)
        #expect(opened.map(\.absoluteString) == ["knot://capture"])
        #expect(!FileManager.default.fileExists(atPath: box.directory.path))
    }
}

struct UnattendedMailboxTests {
    private func box() -> UnattendedCapture.Mailbox {
        .init(directory: FileManager.default.temporaryDirectory.appendingPathComponent("knot-box-\(UUID().uuidString)"))
    }

    /// 网页里的 knot:// 链接写不了这个文件夹里的请求文件，所以光有网址截不了屏
    @Test func urlAloneDoesNothing() {
        #expect(box().take(UUID().uuidString) == nil)
    }

    @Test func requestIsUsedOnce() throws {
        let b = box(), r = UnattendedCapture.Request(kind: .capture)
        try b.post(r)
        #expect(b.take(r.id)?.kind == .capture)
        #expect(b.take(r.id) == nil)
    }

    @Test func staleRequestIsIgnored() throws {
        let b = box(), r = UnattendedCapture.Request(kind: .capture, created: Date(timeIntervalSinceNow: -120))
        try b.post(r)
        #expect(b.take(r.id) == nil)
    }

    @Test func rejectsPathsAsID() throws {
        let b = box(), r = UnattendedCapture.Request(kind: .capture)
        try b.post(r)
        #expect(b.take("../\(b.directory.lastPathComponent)/\(r.id)") == nil)
        #expect(b.take("") == nil)
    }

    @Test func onlyOwnerCanRead() throws {
        let b = box(), r = UnattendedCapture.Request(kind: .capture)
        try b.post(r)
        let fm = FileManager.default
        #expect(try fm.attributesOfItem(atPath: b.directory.path)[.posixPermissions] as? Int == 0o700)
        for name in try fm.contentsOfDirectory(atPath: b.directory.path) {
            #expect(try fm.attributesOfItem(atPath: b.directory.appendingPathComponent(name).path)[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test func urlCarriesOnlyTheID() {
        let r = UnattendedCapture.Request(kind: .record, seconds: 5)
        #expect(KnotURL.action(r.url) == .unattended(r.id))
        #expect(KnotURL.action(URL(string: "knot://unattended")!) == nil)
    }
}

@MainActor
struct UnattendedServiceTests {
    private final class Fake {
        var allowed = true, permission = true, screenUsable = true
        var shots = 0, recorded: [Int] = []
        var hold: CheckedContinuation<Void, Never>?
        var holdRecording = false
    }

    private func make(_ f: Fake) -> (UnattendedCapture.Service, UnattendedCapture.Mailbox) {
        let box = UnattendedCapture.Mailbox(directory: FileManager.default.temporaryDirectory.appendingPathComponent("knot-svc-\(UUID().uuidString)"))
        let s = UnattendedCapture.Service(
            mailbox: box, allowed: { f.allowed }, hasPermission: { f.permission }, screenUsable: { f.screenUsable },
            shoot: { url in f.shots += 1; try Data("IMG".utf8).write(to: url) },
            record: { url, seconds in
                f.recorded.append(seconds)
                if f.holdRecording { await withCheckedContinuation { f.hold = $0 } }
                try Data("MP4".utf8).write(to: url)
            })
        return (s, box)
    }

    private func send(_ kind: UnattendedCapture.Kind, seconds: Int? = nil, _ s: UnattendedCapture.Service, _ box: UnattendedCapture.Mailbox) async throws -> UnattendedCapture.Reply? {
        let r = UnattendedCapture.Request(kind: kind, seconds: seconds)
        try box.post(r)
        await s.handle(r.id)
        return box.takeReply(r.id)
    }

    @Test func capturesWhenAllowed() async throws {
        let f = Fake(), (s, box) = make(f)
        let reply = try await send(.capture, s, box)
        #expect(reply?.ok == true)
        #expect(f.shots == 1)
    }

    @Test func recordsForGivenSeconds() async throws {
        let f = Fake(), (s, box) = make(f)
        let reply = try await send(.record, seconds: 9, s, box)
        #expect(reply?.ok == true)
        #expect(f.recorded == [9])
        #expect(!s.isRecording)
    }

    /// 开关默认关着：不截，也说清楚去哪打开
    @Test func refusesWhenSwitchedOff() async throws {
        let f = Fake(), (s, box) = make(f)
        f.allowed = false
        let reply = try await send(.capture, s, box)
        #expect(reply?.ok == false)
        #expect(reply?.message?.contains("允许命令行截屏和录屏") == true)
        #expect(f.shots == 0)
    }

    @Test func refusesWithoutPermission() async throws {
        let f = Fake(), (s, box) = make(f)
        f.permission = false
        let reply = try await send(.capture, s, box)
        #expect(reply?.ok == false && f.shots == 0)
        #expect(reply?.message?.contains("屏幕与系统录音") == true)
    }

    @Test func refusesWhenScreenLockedOrOff() async throws {
        let f = Fake(), (s, box) = make(f)
        f.screenUsable = false
        let reply = try await send(.record, seconds: 3, s, box)
        #expect(reply?.ok == false && f.recorded.isEmpty)
        #expect(reply?.message?.contains("锁") == true)
    }

    @Test func oneRecordingAtATime() async throws {
        let f = Fake(), (s, box) = make(f)
        f.holdRecording = true
        let first = UnattendedCapture.Request(kind: .record, seconds: 5)
        try box.post(first)
        let task = Task { await s.handle(first.id) }
        while f.hold == nil { await Task.yield() }
        #expect(s.isRecording)
        let second = try await send(.record, seconds: 5, s, box)
        #expect(second?.ok == false)
        f.hold?.resume()
        await task.value
        #expect(box.takeReply(first.id)?.ok == true)
        #expect(f.recorded.count == 1)
    }

    @Test func ignoresUnknownRequest() async {
        let f = Fake(), (s, box) = make(f)
        let id = UUID().uuidString
        await s.handle(id)
        #expect(f.shots == 0)
        #expect(box.takeReply(id) == nil)
    }

    @Test func settingIsOffByDefaultAndPersists() {
        let d = UserDefaults(suiteName: "jt-unattended-\(UUID().uuidString)")!
        let s = AppSettings(defaults: d)
        #expect(!s.allowCLICapture)
        s.allowCLICapture = true
        #expect(AppSettings(defaults: d).allowCLICapture)
    }
}
