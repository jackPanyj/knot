import Testing
import Foundation
@testable import Knot

@MainActor
struct QuickAIFollowUpTests {
    private func vm() -> LauncherViewModel {
        LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-fu-\(UUID().uuidString)")!))
    }

    private func answer(_ m: LauncherViewModel, _ q: String, _ a: String, followUp: Bool = false) async {
        let (s, c) = AsyncThrowingStream<String, Error>.makeStream()
        if followUp { m.followUp(q, stream: s) } else { m.ask(q, modelTitle: "M", stream: s) }
        c.yield(a); c.finish()
        await m.ai.task?.value
    }

    @Test func followUpAppendsTurnAndKeepsHistory() async {
        let m = vm()
        await answer(m, "什么是 CRDT", "一种数据结构")
        #expect(m.ai.history.map(\.question) == ["什么是 CRDT"])
        await answer(m, "举个例子", "G-Counter", followUp: true)
        #expect(m.ai.turns.map(\.question) == ["什么是 CRDT", "举个例子"])
        #expect(m.ai.turns.map(\.answer) == ["一种数据结构", "G-Counter"])
        #expect(m.ai.history.count == 2)
        #expect(m.route == .ai(question: "什么是 CRDT"))
    }

    @Test func newAskStartsFreshConversation() async {
        let m = vm()
        await answer(m, "a", "1")
        await answer(m, "b", "2")
        #expect(m.ai.turns.map(\.question) == ["b"])
    }

    /// 在回答页打字是追问，不是搜索：不能跳回首页
    @Test func typingInAIRouteStays() async {
        let m = vm()
        await answer(m, "a", "1")
        m.query = "再详细点"
        if case .ai = m.route {} else { Issue.record("left ai route") }
        #expect(m.items.isEmpty)
    }

    /// 关掉启动器再打开：有上一轮对话时多一行「接着上次对话问」
    @Test func continueRowWhenConversationExists() async {
        let m = vm()
        m.query = "x"
        #expect(!m.items.contains(.continueAI("x")))
        await answer(m, "a", "1")
        m.route = .home
        m.query = "x"
        #expect(m.items.suffix(3) == [.askAI("x"), .continueAI("x"), .translate("x")])
    }

    @Test func continueAddsToOldConversation() async {
        let m = vm()
        await answer(m, "a", "1")
        m.route = .home
        let (s, c) = AsyncThrowingStream<String, Error>.makeStream()
        m.continueConversation("b", stream: s)
        c.yield("2"); c.finish()
        await m.ai.task?.value
        #expect(m.ai.turns.map(\.question) == ["a", "b"])
        #expect(m.route == .ai(question: "a"))
    }
}

struct AIHistoryRequestTests {
    let history: [AIClient.Turn] = [.init(question: "什么是 CRDT", answer: "一种数据结构")]

    @Test func openAIMessagesIncludeHistory() throws {
        let p = AIProvider.make(.deepseek)
        let r = try #require(AIClient.openAIRequest(provider: p, model: "m", apiKey: "k", system: "S", text: "举个例子", history: history))
        let body = try JSONSerialization.jsonObject(with: try #require(r.httpBody)) as? [String: Any]
        let msgs = try #require(body?["messages"] as? [[String: String]])
        #expect(msgs.map { $0["role"]! } == ["system", "user", "assistant", "user"])
        #expect(msgs.last?["content"] == "举个例子")
    }

    @Test func anthropicMessagesIncludeHistory() throws {
        let r = AIClient.anthropicRequest(model: "m", apiKey: "k", system: "S", text: "举个例子", history: history)
        let body = try JSONSerialization.jsonObject(with: try #require(r.httpBody)) as? [String: Any]
        let msgs = try #require(body?["messages"] as? [[String: String]])
        #expect(msgs.map { $0["role"]! } == ["user", "assistant", "user"])
    }

    /// claude 命令行是一次性调用：把前面的问答整理成对话记录放进这次的输入
    @Test func cliTranscript() {
        let t = AIClient.transcript(history: history, question: "举个例子")
        #expect(t.contains("什么是 CRDT") && t.contains("一种数据结构"))
        #expect(t.hasSuffix("举个例子"))
        #expect(AIClient.transcript(history: [], question: "hi") == "hi")
    }
}
