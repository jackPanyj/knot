import Foundation
import Darwin

/// 运行一个插件：工作目录是插件文件夹，补齐常用 PATH，超时连子进程一起杀
enum PluginRunner {
    static func environment(home: String, folder: URL) -> [String: String] {
        let base = ProcessInfo.processInfo.environment
        var env: [String: String] = ["HOME": home, "KNOT_PLUGIN_DIR": folder.path, "LANG": base["LANG"] ?? "en_US.UTF-8"]
        for k in ["USER", "LOGNAME", "TMPDIR", "SHELL"] { if let v = base[k] { env[k] = v } }
        env["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", home + "/.bun/bin", home + "/.local/bin",
                       "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        return env
    }

    static func run(_ file: PluginFile, home: String = NSHomeDirectory(), timeout: TimeInterval = 25,
                    extraEnvironment: [String: String] = [:]) async throws -> PluginOutput {
        let folder = file.url.deletingLastPathComponent()
        let cmd = file.command
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cmd[0])
        p.arguments = Array(cmd.dropFirst())
        p.currentDirectoryURL = folder
        p.environment = environment(home: home, folder: folder).merging(extraEnvironment) { _, new in new }
        p.standardInput = FileHandle.nullDevice
        // stderr 写临时文件：孙进程拿着也不会卡住我们读
        let errURL = FileManager.default.temporaryDirectory.appendingPathComponent("jt-plugin-\(UUID().uuidString).err")
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errURL) }
        let errHandle = try FileHandle(forWritingTo: errURL)
        p.standardError = errHandle
        let out = Pipe()
        p.standardOutput = out
        let result = RunResult()
        out.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            if chunk.isEmpty {
                h.readabilityHandler = nil
                result.finishOutput()
            } else {
                result.append(chunk)
            }
        }
        p.terminationHandler = { result.setStatus($0.terminationStatus) }
        do {
            try p.run()
        } catch {
            throw WidgetError.message(String(localized: "启动失败：\(error.localizedDescription)"))
        }
        try? errHandle.close()
        let pid = p.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            guard result.timeOut() else { return }
            killTree(pid)
            out.fileHandleForReading.readabilityHandler = nil
        }
        switch await result.wait() {
        case .timedOut:
            throw WidgetError.message(String(localized: "超时（\(Int(timeout)) 秒没结果）"))
        case .done(let status, let data):
            guard status == 0 else {
                let err = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
                let last = err.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
                throw WidgetError.message(last ?? String(localized: "运行失败（退出码 \(status)）"))
            }
            return try PluginOutput.decode(data)
        }
    }

    /// 先杀子孙再杀自己（插件常会再起子进程，比如 python 再调别的命令行工具）
    static func killTree(_ pid: pid_t) {
        for child in children(of: pid) { killTree(child) }
        kill(pid, SIGKILL)
    }

    private static func children(of pid: pid_t) -> [pid_t] {
        var buf = [pid_t](repeating: 0, count: 256)
        let n = proc_listchildpids(pid, &buf, Int32(buf.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return [] }
        return Array(buf.prefix(Int(n))).filter { $0 > 0 }
    }
}

enum WidgetError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { m } else { nil } }
}

/// 子进程的输出、退出码和超时，谁先到谁决定结果
final class RunResult: @unchecked Sendable {
    enum Outcome { case done(Int32, Data), timedOut }
    private let lock = NSLock()
    private var data = Data()
    private var status: Int32?
    private var outputDone = false
    private var outcome: Outcome?
    private var waiter: CheckedContinuation<Outcome, Never>?

    func append(_ d: Data) { lock.withLock { data.append(d) } }
    func finishOutput() { lock.withLock { outputDone = true }; settle() }
    func setStatus(_ s: Int32) { lock.withLock { status = s }; settle() }

    /// 超时：如果还没结束就判超时，返回 true
    func timeOut() -> Bool {
        lock.lock()
        guard outcome == nil else { lock.unlock(); return false }
        outcome = .timedOut
        let w = waiter
        waiter = nil
        lock.unlock()
        w?.resume(returning: .timedOut)
        return true
    }

    private func settle() {
        lock.lock()
        guard outcome == nil, outputDone, let status else { lock.unlock(); return }
        let o = Outcome.done(status, data)
        outcome = o
        let w = waiter
        waiter = nil
        lock.unlock()
        w?.resume(returning: o)
    }

    func wait() async -> Outcome {
        await withCheckedContinuation { c in
            lock.lock()
            if let outcome {
                lock.unlock()
                c.resume(returning: outcome)
            } else {
                waiter = c
                lock.unlock()
            }
        }
    }
}
