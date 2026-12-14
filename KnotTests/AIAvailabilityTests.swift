import Testing
import SwiftUI
@testable import Knot

struct AIAvailabilityTests {
    private func provider(_ kind: AIProvider.Kind, path: String? = nil) -> AIProvider {
        var p = AIProvider.make(kind)
        p.binaryPath = path
        return p
    }

    /// Claude 订阅：本机有 claude 命令行才算能用；要 key 的：填了 key 才算；Ollama 不用 key
    @Test func usable() {
        #expect(provider(.claudeSubscription, path: "/bin/sh").isUsable(apiKey: nil))
        #expect(!provider(.claudeSubscription, path: "/nonexistent/claude").isUsable(apiKey: nil))
        #expect(!provider(.openAI).isUsable(apiKey: nil))
        #expect(!provider(.openAI).isUsable(apiKey: ""))
        #expect(provider(.openAI).isUsable(apiKey: "sk-x"))
        #expect(provider(.ollama).isUsable(apiKey: nil))
    }
}

@MainActor
struct LauncherNoAITests {
    /// 没配好 AI：按 Tab 不进回答页，底部给提示
    @Test func tabShowsHintWhenNoAI() {
        let c = LauncherController(home: { EmptyView() }, detail: { _, _ in EmptyView() })
        c.aiAvailable = { false }
        c.model.query = "什么是 CRDT"
        _ = c.command(#selector(NSResponder.insertTab(_:)))
        #expect(c.model.route == .home)
        #expect(c.model.notice != nil)
        #expect(c.model.query == "什么是 CRDT")
    }

    @Test func tabAsksWhenAvailable() {
        let c = LauncherController(home: { EmptyView() }, detail: { _, _ in EmptyView() })
        c.aiAvailable = { true }
        c.model.query = "hi"
        _ = c.command(#selector(NSResponder.insertTab(_:)))
        #expect(c.model.route != .home)
        #expect(c.model.notice == nil)
    }
}
