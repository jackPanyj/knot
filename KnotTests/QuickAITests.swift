import Testing
import Foundation
@testable import Knot

@MainActor
struct QuickAITests {
    private func vm() -> LauncherViewModel {
        LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-qai-\(UUID().uuidString)")!))
    }

    @Test func askAIRowBeforeTranslate() {
        let m = vm()
        m.query = "什么是 CRDT"
        #expect(m.items.suffix(2) == [.askAI("什么是 CRDT"), .translate("什么是 CRDT")])
    }

    @Test func streamsAnswerIntoAIRoute() async {
        let m = vm()
        let (stream, c) = AsyncThrowingStream<String, Error>.makeStream()
        m.ask("hi", modelTitle: "Claude 订阅 · sonnet", stream: stream)
        #expect(m.route == .ai(question: "hi"))
        #expect(m.ai.state == .loading)
        c.yield("Hel"); c.yield("Hello")
        c.finish()
        await m.ai.task?.value
        #expect(m.ai.answer == "Hello")
        #expect(m.ai.state == .done)
        #expect(m.ai.modelTitle == "Claude 订阅 · sonnet")
    }

    @Test func failureShowsMessage() async {
        let m = vm()
        let (stream, c) = AsyncThrowingStream<String, Error>.makeStream()
        m.ask("hi", modelTitle: "x", stream: stream)
        c.finish(throwing: TranslationError.missingConfig("DeepSeek 的 API key"))
        await m.ai.task?.value
        guard case .failed(let msg) = m.ai.state else { Issue.record("not failed"); return }
        #expect(msg.contains("API key"))
    }

    @Test func noModelConfigured() {
        let m = vm()
        m.ask("hi", modelTitle: nil, stream: nil)
        guard case .failed(let msg) = m.ai.state else { Issue.record("not failed"); return }
        #expect(msg.contains("设置 → AI"))
    }

    /// esc 返回时停掉还在出字的回答
    @Test func leavingRouteCancels() async {
        let m = vm()
        let (stream, c) = AsyncThrowingStream<String, Error>.makeStream()
        m.ask("hi", modelTitle: "x", stream: stream)
        c.yield("partial")
        m.route = .home
        #expect(m.ai.task == nil || m.ai.task?.isCancelled == true)
        c.yield("partial more")
        c.finish()
        #expect(m.ai.answer != "partial more")
    }
}

struct MarkdownBlocksTests {
    @Test func splitsCodeFences() {
        let s = "Use this:\n\n```swift\nlet a = 1\n```\nDone **now**."
        #expect(MarkdownBlocks.split(s) == [.text("Use this:"), .code("let a = 1"), .text("Done **now**.")])
    }

    @Test func unclosedFenceWhileStreaming() {
        #expect(MarkdownBlocks.split("Hi\n```\nlet") == [.text("Hi"), .code("let")])
    }
}
