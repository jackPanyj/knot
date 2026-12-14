import Foundation

enum TranslationError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case timeout
    case binaryNotFound(String)
    case missingConfig(String)
    case languagePackNotInstalled(String)
    case unsupportedLanguage
    case service(String)

    var description: String {
        switch self {
        case .timeout: String(localized: "超时（60 秒没有结果）")
        case .binaryNotFound(let path): String(localized: "找不到 Claude 命令行：\(path)")
        case .missingConfig(let what): String(localized: "还没配置：\(what)")
        case .languagePackNotInstalled(let pair): String(localized: "系统翻译语言包未下载（\(pair)）：系统设置 → 通用 → 语言与地区 → 翻译语言")
        case .unsupportedLanguage: String(localized: "系统翻译不支持这对语言")
        case .service(let msg): msg
        }
    }
}

/// 一个翻译服务。每次 yield 的是「到目前为止的完整译文」，不是增量
protocol TranslationEngine: Sendable {
    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error>
}

enum TranslationEngineFactory {
    static func make(_ c: TranslationServiceConfig, providers: [AIProvider]) -> TranslationEngine {
        switch c.kind {
        case .apple: return AppleTranslationEngine()
        case .google: return GoogleTranslateEngine()
        // 老格式在启动时已迁成 .ai；万一还有，按引用同 id 的服务处理
        case .ai, .claudeCLI, .openAICompatible, .anthropic:
            let id = c.providerID ?? c.id
            return AITranslationEngine(provider: providers.first { $0.id == id }, model: c.model ?? "")
        }
    }
}

extension AsyncThrowingStream where Element == String, Failure == Error {
    /// 把一个返回整段结果的异步函数包成流
    static func single(_ work: @escaping @Sendable () async throws -> String) -> Self {
        AsyncThrowingStream { continuation in
            let task = Task {
                do { continuation.yield(try await work()); continuation.finish() } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension TranslationError {
    /// 让 error.localizedDescription 显示真正的原因，而不是「未能完成操作」
    var errorDescription: String? { description }
}
