import Foundation

/// 通过本机已登录的 Claude Code 命令行翻译，用的是 Claude 订阅额度
struct ClaudeCLIEngine: TranslationEngine {
    var binaryPath: String
    var model: String
    var timeout: Duration = .seconds(60)

    static func arguments(model: String, system: String, text: String) -> [String] {
        var args = ["-p", "--model", model, "--strict-mcp-config", "--tools", "", "--setting-sources", "",
                    "--no-session-persistence", "--output-format", "stream-json", "--include-partial-messages",
                    "--verbose", "--system-prompt", system]
        // 原文以 - 开头时，用 -- 隔开，免得被当成参数
        if text.hasPrefix("-") { args.append("--") }
        args.append(text)
        return args
    }

    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        complete(system: Prompt.system(to: to), text: text)
    }

    /// 任意系统提示词 + 用户输入（翻译、问 AI 共用）
    func complete(system: String, text: String) -> AsyncThrowingStream<String, Error> {
        let path = binaryPath, model = model, timeout = timeout
        return AsyncThrowingStream { continuation in
            guard FileManager.default.isExecutableFile(atPath: path) else {
                continuation.finish(throwing: TranslationError.binaryNotFound(path))
                return
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = Self.arguments(model: model, system: system, text: text)
            process.currentDirectoryURL = AppPaths.claudeCwd
            var env = ProcessInfo.processInfo.environment
            env["CLAUDECODE"] = nil
            env["CLAUDE_CODE_ENTRYPOINT"] = nil
            env["PATH"] = (env["PATH"].map { $0 + ":" } ?? "") + "/usr/bin:/bin:/usr/sbin:/opt/homebrew/bin"
            process.environment = env
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice

            let state = CLIState()
            let exit = ExitWaiter()
            // 用 terminationHandler 拿退出码：后台线程没有 run loop，waitUntilExit 可能一直等不到
            process.terminationHandler = { exit.set($0.terminationStatus) }
            let reader = Task.detached {
                var acc = ""
                do {
                    for try await line in out.fileHandleForReading.bytes.lines {
                        if let d = StreamParsers.claudeCLIDelta(fromJSONLine: line) {
                            acc += d
                            continuation.yield(acc)
                        } else if let r = StreamParsers.claudeCLIResult(fromJSONLine: line) {
                            if r.isError {
                                state.finish { continuation.finish(throwing: TranslationError.service(r.text ?? String(localized: "Claude 返回错误"))) }
                                return
                            }
                            if let full = r.text, full != acc { continuation.yield(full) }
                        }
                    }
                    // 管道读到头时进程不一定已退出；直接读 terminationStatus 会抛异常把 App 弄崩
                    let status = await exit.wait()
                    state.finish {
                        if acc.isEmpty && status != 0 {
                            continuation.finish(throwing: TranslationError.service(String(localized: "Claude 命令行退出（代码 \(status)），可能没登录")))
                        } else {
                            continuation.finish()
                        }
                    }
                } catch {
                    state.finish { continuation.finish(throwing: error) }
                }
            }
            let timer = Task.detached {
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                state.finish {
                    process.terminate()
                    continuation.finish(throwing: TranslationError.timeout)
                }
            }
            continuation.onTermination = { _ in
                timer.cancel()
                reader.cancel()
                if process.isRunning { process.terminate() }
            }
            do {
                try process.run()
            } catch {
                state.finish { continuation.finish(throwing: TranslationError.binaryNotFound(path)) }
            }
        }
    }
}

/// 保证流只结束一次
final class CLIState: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func finish(_ body: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}

/// 等子进程退出，拿到退出码
final class ExitWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []

    func set(_ s: Int32) {
        lock.lock()
        status = s
        let w = waiters
        waiters = []
        lock.unlock()
        w.forEach { $0.resume(returning: s) }
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { c in
            lock.lock()
            if let status {
                lock.unlock()
                c.resume(returning: status)
            } else {
                waiters.append(c)
                lock.unlock()
            }
        }
    }
}
