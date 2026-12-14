import Testing
import Foundation
@testable import Knot

struct RequestBuilderTests {
    private func json(_ r: URLRequest) throws -> [String: Any] {
        let body = try #require(r.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test func openAIRequest() throws {
        let p = AIProvider(kind: .openAICompatible, name: "DeepSeek", baseURL: "https://api.deepseek.com/v1")
        let r = try #require(AIClient.openAIRequest(provider: p, model: "deepseek-chat", apiKey: "k", system: "S", text: "T"))
        #expect(r.url?.absoluteString == "https://api.deepseek.com/v1/chat/completions")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        #expect(r.httpMethod == "POST")
        let body = try json(r)
        #expect(body["stream"] as? Bool == true)
        #expect(body["model"] as? String == "deepseek-chat")
        let msgs = try #require(body["messages"] as? [[String: String]])
        #expect(msgs == [["role": "system", "content": "S"], ["role": "user", "content": "T"]])
    }

    @Test func openAITrailingSlashNoDoubleSlash() throws {
        let p = AIProvider(kind: .openAICompatible, name: "x", baseURL: "http://localhost:11434/v1/")
        let r = try #require(AIClient.openAIRequest(provider: p, model: "qwen", apiKey: nil, system: "S", text: "T"))
        #expect(r.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
    }

    @Test func openAINoKeyNoAuthorization() {
        let p = AIProvider(kind: .openAICompatible, name: "x", baseURL: "http://localhost:11434/v1")
        #expect(AIClient.openAIRequest(provider: p, model: "qwen", apiKey: "", system: "S", text: "T")?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func anthropicRequest() throws {
        let r = AIClient.anthropicRequest(model: "claude-haiku-5-5", apiKey: "k", system: "S", text: "T")
        #expect(r.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == "k")
        #expect(r.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let body = try json(r)
        #expect(body["stream"] as? Bool == true)
        #expect(body["max_tokens"] as? Int == 4096)
        #expect(body["system"] as? String == "S")
        #expect(body["model"] as? String == "claude-haiku-5-5")
    }

    @Test func promptMentionsTargetAndFormatting() {
        let p = Prompt.system(to: Locale.Language(identifier: "zh-Hans"))
        #expect(p.contains("Simplified Chinese"))
        #expect(p.localizedCaseInsensitiveContains("only"))
        #expect(p.localizedCaseInsensitiveContains("line break"))
    }
}
