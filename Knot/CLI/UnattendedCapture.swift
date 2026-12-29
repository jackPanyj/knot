import AppKit
import ScreenCaptureKit

/// 不用人框选的整屏截图、录屏：`knot capture --full`、`knot record --full --duration N`（远程登录、脚本用）。
///
/// 截屏权限跟着 App 走，从远程登录里跑的命令行拿不到，所以要让正在运行的 Knot 来截：
/// 命令行把请求写进只有本人能读写的文件夹，再用 knot://unattended?id=… 叫一声；Knot 截好放回同一个文件夹，命令行拿走放到目标位置。
/// 网址里只有编号：网页里的 knot:// 链接写不了请求文件，光有网址什么也不会发生。
enum UnattendedCapture {
    enum Kind: String, Codable, Sendable { case capture, record }

    struct Request: Codable, Equatable, Sendable {
        var id = UUID().uuidString
        var kind: Kind
        var seconds: Int?
        var created = Date()

        var url: URL { URL(string: "knot://unattended?id=\(id)")! }
    }

    struct Reply: Codable, Equatable, Sendable {
        var ok: Bool
        var message: String?
    }

    static let durations = 1...3600

    /// 命令行等多久：每隔 poll 看一眼，录屏时长之外再等 grace
    struct Patience: Sendable {
        var poll: Duration = .milliseconds(100)
        var grace: Duration = .seconds(20)
    }

    // MARK: - 中转文件夹

    struct Mailbox: Sendable {
        let directory: URL
        static var standard: Mailbox { Mailbox(directory: AppPaths.support.appendingPathComponent("unattended")) }
        /// 请求过了这么久还没人处理就作废：不能过后突然截一张
        static let freshness: TimeInterval = 60

        /// 编号要拼进路径，只认 UUID
        private func file(_ id: String, _ suffix: String) -> URL? {
            guard let uuid = UUID(uuidString: id) else { return nil }
            return directory.appendingPathComponent(uuid.uuidString + suffix)
        }

        func post(_ r: Request) throws {
            let fm = FileManager.default
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            guard let url = file(r.id, ".request.json") else { throw CocoaError(.fileWriteInvalidFileName) }
            try write(JSONEncoder().encode(r), to: url)
        }

        /// 取走请求（只能取一次）
        func take(_ id: String) -> Request? {
            guard let url = file(id, ".request.json"), let data = try? Data(contentsOf: url) else { return nil }
            try? FileManager.default.removeItem(at: url)
            guard let r = try? JSONDecoder().decode(Request.self, from: data), abs(r.created.timeIntervalSinceNow) < Self.freshness else { return nil }
            return r
        }

        func output(for r: Request) -> URL { directory.appendingPathComponent(r.id + (r.kind == .capture ? ".png" : ".mp4")) }

        func reply(_ reply: Reply, to id: String) {
            guard let url = file(id, ".reply.json"), let data = try? JSONEncoder().encode(reply) else { return }
            try? write(data, to: url)
        }

        func takeReply(_ id: String) -> Reply? {
            guard let url = file(id, ".reply.json"), let data = try? Data(contentsOf: url) else { return nil }
            try? FileManager.default.removeItem(at: url)
            return try? JSONDecoder().decode(Reply.self, from: data)
        }

        /// 这次请求留下的都删掉
        func discard(_ r: Request) {
            for url in [file(r.id, ".request.json"), file(r.id, ".reply.json"), output(for: r)] {
                if let url { try? FileManager.default.removeItem(at: url) }
            }
        }

        /// 先写好再改名：另一头不会读到半截
        private func write(_ data: Data, to url: URL) throws {
            let tmp = url.appendingPathExtension("tmp")
            guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.moveItem(at: tmp, to: url)
        }
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // MARK: - 命令行这一头

    /// 请 Knot 截 / 录，等它做完，返回中转文件夹里的结果
    static func request(_ r: Request, mailbox: Mailbox, patience: Patience, open: (URL) -> Bool) async throws -> URL {
        try mailbox.post(r)
        guard open(r.url) else {
            mailbox.discard(r)
            throw Failure(message: String(localized: "没能打开 Knot"))
        }
        let deadline = ContinuousClock.now + patience.grace + .seconds(r.seconds ?? 0)
        while true {
            if let reply = mailbox.takeReply(r.id) {
                if reply.ok { return mailbox.output(for: r) }
                mailbox.discard(r)
                throw Failure(message: reply.message ?? String(localized: "没截成"))
            }
            if ContinuousClock.now >= deadline { break }
            try await Task.sleep(for: patience.poll)
        }
        mailbox.discard(r)
        throw Failure(message: String(localized: "Knot 没有回应：可能版本太旧，更新后再试"))
    }

    // MARK: - App 这一头

    @MainActor
    final class Service {
        private let mailbox: Mailbox
        private let allowed: () -> Bool
        private let hasPermission: () -> Bool
        private let screenUsable: () -> Bool
        private let shoot: (URL) async throws -> Void
        private let record: (URL, Int) async throws -> Void
        /// 正在录：这时不能重启 Knot，也不再接第二个录屏
        private(set) var isRecording = false

        init(mailbox: Mailbox = .standard, allowed: @escaping () -> Bool,
             hasPermission: @escaping () -> Bool = { Permissions.screenRecording }, screenUsable: @escaping () -> Bool = Screen.usable,
             shoot: @escaping (URL) async throws -> Void, record: @escaping (URL, Int) async throws -> Void) {
            self.mailbox = mailbox
            self.allowed = allowed
            self.hasPermission = hasPermission
            self.screenUsable = screenUsable
            self.shoot = shoot
            self.record = record
        }

        func handle(_ id: String) async {
            guard let r = mailbox.take(id) else { knotLog("unattended: no such request", level: "warn"); return }
            if let reason = refusal(r) {
                knotLog("unattended \(r.kind.rawValue): refused", level: "warn")
                mailbox.reply(.init(ok: false, message: reason), to: id)
                return
            }
            do {
                switch r.kind {
                case .capture: try await shoot(mailbox.output(for: r))
                case .record:
                    isRecording = true
                    defer { isRecording = false }
                    try await record(mailbox.output(for: r), r.seconds ?? durations.lowerBound)
                }
                knotLog("unattended \(r.kind.rawValue): done")
                mailbox.reply(.init(ok: true), to: id)
            } catch {
                knotLog("unattended \(r.kind.rawValue) failed: \(error.localizedDescription)", level: "error")
                mailbox.reply(.init(ok: false, message: error.localizedDescription), to: id)
            }
        }

        private func refusal(_ r: Request) -> String? {
            if !allowed() { return String(localized: "要先在 Knot 的 设置 → 通用 里打开「允许命令行截屏和录屏」") }
            if !hasPermission() { return String(localized: "Knot 还没有录屏权限：在 系统设置 → 隐私与安全性 → 屏幕与系统录音 里允许 Knot") }
            if !screenUsable() { return String(localized: "屏幕锁着或关着，点亮并解锁后再试") }
            if r.kind == .record, isRecording { return String(localized: "已经在录了，等这一段录完") }
            return nil
        }
    }

    // MARK: - 真正去截、去录（主屏幕，带菜单栏的那块）

    enum Screen {
        static func usable() -> Bool {
            !ScreenLock.isLocked && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        }

        static func shoot(to url: URL) async throws {
            guard let shot = try await ScreenCapturer.freezeAll(only: CGMainDisplayID()).first else { throw CaptureError.windowNotFound }
            try CaptureExporter.png(shot.image, scale: shot.scale).write(to: url)
        }

        /// 不录声音。在菜单栏点了停止共享就到此为止，已经录下的照样留着
        @MainActor
        static func record(to url: URL, seconds: Int, downscale: Bool, showClicks: Bool) async throws {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == CGMainDisplayID() }) else { throw CaptureError.windowNotFound }
            let recorder = ScreenRecorder()
            let timer = Task { try? await Task.sleep(for: .seconds(seconds)) }
            recorder.onInterrupted = { _ in timer.cancel() }
            let scale = RecordGeometry.outputScale(screen: screen.backingScaleFactor, downscale: downscale)
            try await recorder.start(.region(displayID: CGMainDisplayID(), selection: screen.frame, screenFrame: screen.frame, scale: scale),
                                     to: url, systemAudio: false, microphone: false, showClicks: showClicks, excluding: [])
            await timer.value
            guard await recorder.stop() != nil else { throw Failure(message: String(localized: "录屏没保存成功")) }
        }
    }
}
