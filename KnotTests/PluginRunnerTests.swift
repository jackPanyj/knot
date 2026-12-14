import Testing
import Foundation
@testable import Knot

struct PluginRunnerTests {
    private func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func plugin(_ dir: URL, _ name: String, _ body: String) throws -> PluginFile {
        let url = dir.appendingPathComponent(name)
        try body.write(to: url, atomically: true, encoding: .utf8)
        return PluginFile(url: url)
    }

    @Test func runsAndDecodes() async throws {
        let p = try plugin(try folder(), "hello.sh", #"echo '{"title":"Hi","stat":{"text":"42"}}'"#)
        let out = try await PluginRunner.run(p, home: NSHomeDirectory())
        #expect(out.title == "Hi")
        #expect(out.pages.first?.stat?.text == "42")
    }

    @Test func failureShowsLastStderrLine() async throws {
        let p = try plugin(try folder(), "bad.sh", "echo noise >&2\necho 'token 没找到' >&2\nexit 3")
        await #expect { _ = try await PluginRunner.run(p, home: NSHomeDirectory()) } throws: {
            "\($0.localizedDescription)" == "token 没找到"
        }
    }

    @Test func failureWithoutStderrShowsExitCode() async throws {
        let p = try plugin(try folder(), "bad.sh", "exit 2")
        await #expect { _ = try await PluginRunner.run(p, home: NSHomeDirectory()) } throws: {
            $0.localizedDescription.contains("退出码 2")
        }
    }

    /// 孙进程拿着输出管道不放时，超时也要按时返回
    @Test func timeoutEvenWhenGrandchildHoldsPipe() async throws {
        let p = try plugin(try folder(), "slow.sh", "sh -c 'sleep 30'\necho '{}'")
        let start = Date()
        await #expect { _ = try await PluginRunner.run(p, home: NSHomeDirectory(), timeout: 1) } throws: {
            $0.localizedDescription.contains("超时")
        }
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// 超时后插件起的子进程也要被杀掉，不留在后台
    @Test func timeoutKillsChildren() async throws {
        let dir = try folder()
        let p = try plugin(dir, "spawn.sh", "sleep 30 &\necho $! > child.pid\nwait")
        await #expect { _ = try await PluginRunner.run(p, home: NSHomeDirectory(), timeout: 1) } throws: { _ in true }
        try await Task.sleep(for: .milliseconds(300))
        let pid = pid_t(try String(contentsOf: dir.appendingPathComponent("child.pid"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
        #expect(kill(pid, 0) != 0)
    }

    @Test func environmentAndWorkingDirectory() async throws {
        let dir = try folder()
        let p = try plugin(dir, "env.sh", #"printf '{"title":"%s","value":"%s","stat":{"text":"%s"}}' "$KNOT_PLUGIN_DIR" "$(pwd -P)" "$PATH""#)
        let out = try await PluginRunner.run(p, home: NSHomeDirectory())
        let real = dir.resolvingSymlinksInPath().path
        #expect(out.title == dir.path)
        #expect(out.pages[0].value.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == real)
        let path = out.pages[0].stat?.text ?? ""
        #expect(path.contains("/opt/homebrew/bin"))
        #expect(path.contains(NSHomeDirectory() + "/.bun/bin"))
    }

    @Test func badOutputIsExplained() async throws {
        let p = try plugin(try folder(), "junk.sh", "echo hello")
        await #expect { _ = try await PluginRunner.run(p, home: NSHomeDirectory()) } throws: {
            $0.localizedDescription.contains("不是 JSON")
        }
    }
}
