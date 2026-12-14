import Foundation
import Translation

/// 系统自带翻译：离线、免费；语言包要先在系统设置里下载
struct AppleTranslationEngine: TranslationEngine {
    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        .single {
            guard let source = from ?? LanguageRouter.detect(text) else { throw TranslationError.unsupportedLanguage }
            if source.languageCode == to.languageCode && source.script == to.script { return text }
            let status = await LanguageAvailability().status(from: source, to: to)
            switch status {
            case .installed: break
            case .supported:
                throw TranslationError.languagePackNotInstalled("\(source.minimalIdentifier) → \(to.minimalIdentifier)")
            default: throw TranslationError.unsupportedLanguage
            }
            let session = TranslationSession(installedSource: source, target: to)
            return try await session.translate(text).targetText
        }
    }
}
