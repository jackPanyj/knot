import Foundation

/// 一个翻译服务的配置。API key 不在这里，存钥匙串（account = id.uuidString）
struct TranslationServiceConfig: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        /// ai = 用「AI 模型与服务」里的某个服务；claudeCLI / openAICompatible / anthropic 是老格式，启动时迁成 ai
        case apple, google, ai, claudeCLI, openAICompatible, anthropic
    }

    var id: UUID = UUID()
    var kind: Kind
    var name: String
    var enabled: Bool = true
    var baseURL: String?
    var model: String?
    var binaryPath: String?
    /// kind == .ai 时用哪个 AI 服务
    var providerID: UUID?

    static let defaultClaudePath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/bin/claude").path

    /// 去掉这台 Mac 用不了的服务（系统翻译要 macOS 26）
    static func usable(_ list: [TranslationServiceConfig], appleAvailable: Bool = AppleTranslationEngine.isAvailable) -> [TranslationServiceConfig] {
        appleAvailable ? list : list.filter { $0.kind != .apple }
    }

    static let defaults: [TranslationServiceConfig] = [
        TranslationServiceConfig(kind: .apple, name: String(localized: "系统翻译")),
        TranslationServiceConfig(kind: .google, name: String(localized: "Google 翻译")),
        TranslationServiceConfig(kind: .ai, name: String(localized: "Claude 订阅"), model: "haiku", providerID: AIProvider.defaultClaudeID),
    ]
}
