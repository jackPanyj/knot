import Testing
import Foundation
@testable import Knot

struct AIClientTests {
    /// 走 OpenAI 接口的服务：地址取服务里的（没填用默认），模型用传进来的
    @Test func openAIStyleRequest() throws {
        var p = AIProvider.make(.deepseek)
        p.baseURL = "https://api.deepseek.com/v1/"
        let r = try #require(AIClient.openAIRequest(provider: p, model: "deepseek-chat", apiKey: "k", system: "S", text: "hi"))
        #expect(r.url?.absoluteString == "https://api.deepseek.com/v1/chat/completions")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        let body = try JSONSerialization.jsonObject(with: try #require(r.httpBody)) as? [String: Any]
        #expect(body?["model"] as? String == "deepseek-chat")
    }

    @Test func ollamaWithoutKeyHasNoAuthHeader() throws {
        let r = try #require(AIClient.openAIRequest(provider: AIProvider.make(.ollama), model: "qwen3", apiKey: nil, system: "S", text: "hi"))
        #expect(r.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func anthropicRequestUsesModel() throws {
        let r = AIClient.anthropicRequest(model: "claude-sonnet-5-5", apiKey: "k", system: "S", text: "hi")
        let body = try JSONSerialization.jsonObject(with: try #require(r.httpBody)) as? [String: Any]
        #expect(body?["model"] as? String == "claude-sonnet-5-5")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == "k")
    }

    @Test func missingKeyFailsWithClearMessage() async {
        var p = AIProvider.make(.openAI)
        p.models = ["gpt-x"]
        await #expect {
            for try await _ in AIClient.stream(provider: p, model: "gpt-x", system: "S", text: "hi", apiKey: nil) {}
        } throws: { "\($0)".contains("API key") }
    }

    /// 翻译引用的 AI 服务被删了或关了：这张卡报错，不崩
    @Test func translationWithMissingProvider() async {
        let c = TranslationServiceConfig(kind: .ai, name: "AI", model: "x", providerID: UUID())
        let engine = TranslationEngineFactory.make(c, providers: [])
        await #expect {
            for try await _ in engine.translate("hi", from: nil, to: Locale.Language(identifier: "zh-Hans")) {}
        } throws: { "\($0)".contains("AI 服务") }
    }

    @Test func modelsListParsing() throws {
        let openai = #"{"data":[{"id":"gpt-b"},{"id":"gpt-a"}]}"#
        #expect(try AIClient.parseModels(Data(openai.utf8)) == ["gpt-a", "gpt-b"])
        let ollama = #"{"object":"list","data":[{"id":"qwen3:8b","object":"model"}]}"#
        #expect(try AIClient.parseModels(Data(ollama.utf8)) == ["qwen3:8b"])
        #expect(throws: (any Error).self) { try AIClient.parseModels(Data(#"{"error":{"message":"bad key"}}"#.utf8)) }
    }

    @Test func modelsRequest() throws {
        let r = try #require(AIClient.modelsRequest(provider: AIProvider.make(.anthropic), apiKey: "k"))
        #expect(r.url?.absoluteString == "https://api.anthropic.com/v1/models")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == "k")
        #expect(AIClient.modelsRequest(provider: AIProvider.make(.claudeSubscription), apiKey: nil) == nil)
    }
}
