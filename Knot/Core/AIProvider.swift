import Foundation

/// 一个 AI 服务（类似 Raycast 的 Provider）。API key 不在这里，存钥匙串（account = id.uuidString）
struct AIProvider: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case claudeSubscription, anthropic, openAI, deepseek, openRouter, ollama, openAICompatible

        var title: String {
            switch self {
            case .claudeSubscription: String(localized: "Claude 订阅")
            case .anthropic: "Anthropic"
            case .openAI: "OpenAI"
            case .deepseek: "DeepSeek"
            case .openRouter: "OpenRouter"
            case .ollama: "Ollama"
            case .openAICompatible: String(localized: "OpenAI 兼容")
            }
        }

        /// 走 OpenAI 的 /chat/completions 接口
        var isOpenAIStyle: Bool { ![.claudeSubscription, .anthropic].contains(self) }

        var needsKey: Bool { ![.claudeSubscription, .ollama].contains(self) }

        var defaultBaseURL: String? {
            switch self {
            case .openAI: "https://api.openai.com/v1"
            case .deepseek: "https://api.deepseek.com/v1"
            case .openRouter: "https://openrouter.ai/api/v1"
            case .ollama: "http://localhost:11434/v1"
            case .anthropic: "https://api.anthropic.com/v1"
            case .claudeSubscription, .openAICompatible: nil
            }
        }

        var defaultModels: [String] {
            switch self {
            case .claudeSubscription: ["haiku", "sonnet", "opus"]
            case .anthropic: ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"]
            case .deepseek: ["deepseek-chat"]
            case .openAI, .openRouter, .ollama, .openAICompatible: []
            }
        }
    }

    var id: UUID = UUID()
    var kind: Kind
    var name: String
    var enabled: Bool = true
    var baseURL: String?
    /// Claude 订阅：claude 命令行的位置
    var binaryPath: String?
    var models: [String] = []

    static let defaultClaudePath = TranslationServiceConfig.defaultClaudePath
    /// 新装时自带的 Claude 订阅（固定 id，默认翻译服务引用它）
    static let defaultClaudeID = UUID(uuidString: "6A0C1A0D-0000-4000-8000-00000000C1A0")!
    static let defaultClaude = AIProvider(id: defaultClaudeID, kind: .claudeSubscription, name: String(localized: "Claude 订阅"),
                                          binaryPath: defaultClaudePath, models: Kind.claudeSubscription.defaultModels)

    static func make(_ kind: Kind) -> AIProvider {
        AIProvider(kind: kind, name: kind.title, baseURL: kind.defaultBaseURL,
                   binaryPath: kind == .claudeSubscription ? defaultClaudePath : nil, models: kind.defaultModels)
    }
}

/// 某个服务的某个模型
struct AIModelRef: Codable, Hashable, Sendable {
    var providerID: UUID
    var model: String
}

extension AIProvider {
    static func models(fromText text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func text(fromModels models: [String]) -> String { models.joined(separator: ", ") }
}

extension AIModelRef {
    func title(in providers: [AIProvider]) -> String {
        (providers.first { $0.id == providerID }?.name ?? String(localized: "（已删除的服务）")) + " · " + model
    }
}

extension AIProvider {
    /// 能不能直接用：Claude 订阅要本机有 claude 命令行；要 key 的要填了 key；Ollama 不用 key
    func isUsable(apiKey: String?) -> Bool {
        switch kind {
        case .claudeSubscription:
            FileManager.default.isExecutableFile(atPath: binaryPath ?? AIProvider.defaultClaudePath)
        default:
            !kind.needsKey || !(apiKey ?? "").isEmpty
        }
    }
}
