import Testing
import Foundation
@testable import Knot

struct URLInboxTests {
    let a = URL(string: "knot://capture")!, b = URL(string: "knot://record")!

    /// Knot 没开时 `knot capture`：网址比功能接好来得早，要等接好再处理
    @Test func holdsURLsUntilReady() {
        var box = URLInbox()
        #expect(box.receive([a]).isEmpty)
        #expect(box.open() == [a])
        #expect(box.receive([b]) == [b])
        #expect(box.open().isEmpty)
    }
}

struct CLIAppEnvironmentTests {
    /// KNOT_CLI=1 传给被启动的 Knot.app 的话，它会当成命令行跑，不开界面
    @Test func doesNotLeakCLIFlag() {
        #expect(KnotCLI.appEnvironment(["KNOT_CLI": "1", "PATH": "/bin"]) == ["PATH": "/bin"])
    }
}

@MainActor
struct StartGateTests {
    @Test func undoesStepFinishedAfterStop() async {
        let gate = StartGate()
        var undone: [Int] = []
        await #expect(throws: CancellationError.self) {
            _ = try await gate.step({ gate.stop(); return 7 }, undo: { undone.append($0) })
        }
        #expect(undone == [7])
    }

    @Test func doesNotRunStepsAfterStop() async {
        let gate = StartGate()
        gate.stop()
        var ran = false
        _ = try? await gate.step { ran = true }
        #expect(!ran)
    }

    @Test func passesValueThrough() async throws {
        #expect(try await StartGate().step { 3 } == 3)
    }
}

/// 设置里的 API key 输入框
struct SecretFieldTests {
    @Test func unreadableKeyIsNeverOverwritten() {
        var f = SecretField()
        let shown = f.load { throw CocoaError(.fileReadNoPermission) }
        let saves = ["", "sk-new"].map { f.shouldSave($0) }
        #expect(shown == "" && f.unreadable)
        #expect(saves == [false, true])   // 显示成空的不等于用户清空了；真的填了新的就存
    }

    @Test func showingSavedKeyDoesNotWrite() {
        var f = SecretField()
        let shown = f.load { "sk-1" }
        let saves = ["sk-1", "", ""].map { f.shouldSave($0) }
        #expect(shown == "sk-1")
        #expect(saves == [false, true, false])   // 用户清空才删，删过不重复删
    }
}
