import Foundation

/// 调 AI 服务的统一入口：翻译和启动器问 AI 都走这里。每次 yield 的是「到目前为止的完整回答」
enum AIClient {
    /// 多轮对话里已经完成的一问一答
    struct Turn: Sendable, Equatable {
        var question: String
        var answer: String
    }

    static func stream(provider p: AIProvider, model: String, system: String, text: String,
                       history: [Turn] = [], apiKey: String?) -> AsyncThrowingStream<String, Error> {
        switch p.kind {
        case .claudeSubscription:
            return ClaudeCLIEngine(binaryPath: p.binaryPath ?? AIProvider.defaultClaudePath, model: model)
                .complete(system: system, text: transcript(history: history, question: text))
        case .anthropic:
            guard let apiKey, !apiKey.isEmpty else { return fail(.missingConfig(String(localized: "\(p.name) 的 API key"))) }
            return SSE.stream(anthropicRequest(model: model, apiKey: apiKey, system: system, text: text, history: history),
                              delta: StreamParsers.anthropicDelta, error: StreamParsers.anthropicError)
        default:
            if p.kind.needsKey && (apiKey ?? "").isEmpty { return fail(.missingConfig(String(localized: "\(p.name) 的 API key"))) }
            guard !model.isEmpty, let req = openAIRequest(provider: p, model: model, apiKey: apiKey, system: system, text: text, history: history) else {
                return fail(.missingConfig(String(localized: "\(p.name) 的地址或模型")))
            }
            return SSE.stream(req, delta: StreamParsers.openAIDelta, error: StreamParsers.openAIError)
        }
    }

    /// 从钥匙串取 key 再调
    static func stream(provider p: AIProvider, model: String, system: String, text: String,
                       history: [Turn] = []) -> AsyncThrowingStream<String, Error> {
        stream(provider: p, model: model, system: system, text: text, history: history, apiKey: Keychain.get(account: p.id.uuidString))
    }

    /// claude 命令行每次都是新调用：把前面的问答整理成对话记录，和这次的问题一起发
    static func transcript(history: [Turn], question: String) -> String {
        guard !history.isEmpty else { return question }
        let past = history.map { "User: \($0.question)\n\nAssistant: \($0.answer)" }.joined(separator: "\n\n")
        return "<conversation_so_far>\n\(past)\n</conversation_so_far>\n\nContinue the conversation. The user's new message:\n\n\(question)"
    }

    private static func messages(_ history: [Turn], _ text: String) -> [[String: String]] {
        history.flatMap { [["role": "user", "content": $0.question], ["role": "assistant", "content": $0.answer]] }
            + [["role": "user", "content": text]]
    }

    private static func fail(_ e: TranslationError) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: e) }
    }

    private static func base(_ p: AIProvider) -> String? {
        var base = (p.baseURL ?? p.kind.defaultBaseURL ?? "").trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base)?.scheme == nil ? nil : base
    }

    static func openAIRequest(provider p: AIProvider, model: String, apiKey: String?, system: String, text: String,
                              history: [Turn] = []) -> URLRequest? {
        guard let base = base(p), let url = URL(string: base + "/chat/completions") else { return nil }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 60
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty { r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let body: [String: Any] = [
            "model": model, "stream": true,
            "messages": [["role": "system", "content": system]] + messages(history, text),
        ]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return r
    }

    static func anthropicRequest(model: String, apiKey: String, system: String, text: String, history: [Turn] = []) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 60
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        let body: [String: Any] = [
            "model": model, "max_tokens": 4096, "stream": true, "system": system,
            "messages": messages(history, text),
        ]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return r
    }

    // MARK: 获取模型列表

    /// Claude 订阅没有列模型的接口，返回 nil
    static func modelsRequest(provider p: AIProvider, apiKey: String?) -> URLRequest? {
        guard p.kind != .claudeSubscription, let base = base(p), let url = URL(string: base + "/models") else { return nil }
        var r = URLRequest(url: url)
        r.timeoutInterval = 15
        if p.kind == .anthropic {
            r.setValue(apiKey ?? "", forHTTPHeaderField: "x-api-key")
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if let apiKey, !apiKey.isEmpty {
            r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return r
    }

    /// OpenAI、Anthropic、Ollama 都是 {"data":[{"id":…}]}
    static func parseModels(_ data: Data) throws -> [String] {
        struct Resp: Decodable { struct M: Decodable { var id: String }; var data: [M] }
        if let r = try? JSONDecoder().decode(Resp.self, from: data) { return r.data.map(\.id).sorted() }
        throw TranslationError.service(SSE.message(fromErrorBody: String(decoding: data, as: UTF8.self)))
    }

    static func fetchModels(provider p: AIProvider) async throws -> [String] {
        guard let req = modelsRequest(provider: p, apiKey: Keychain.get(account: p.id.uuidString)) else { return p.kind.defaultModels }
        let (data, _) = try await URLSession.shared.data(for: req)
        return try parseModels(data)
    }
}

/// 「AI 翻译」：用某个 AI 服务的某个模型翻译
struct AITranslationEngine: TranslationEngine {
    var provider: AIProvider?
    var model: String

    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        guard let provider, provider.enabled else {
            return AsyncThrowingStream { $0.finish(throwing: TranslationError.missingConfig(String(localized: "AI 服务（在设置 → AI 里添加或打开）"))) }
        }
        return AIClient.stream(provider: provider, model: model, system: Prompt.system(to: to), text: text)
    }
}
