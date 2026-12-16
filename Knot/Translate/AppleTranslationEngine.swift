import Foundation
import Translation

/// 系统自带翻译：离线、免费；语言包要先在系统设置里下载
struct AppleTranslationEngine: TranslationEngine {
    /// 直接调用系统翻译的接口 macOS 26 才有
    static var isAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        .single {
            guard #available(macOS 26, *) else { throw TranslationError.service(String(localized: "系统翻译需要 macOS 26 或更新")) }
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
            return Self.normalize(try await session.translate(text).targetText, to: to)
        }
    }

    /// 系统翻译偶尔把几个字翻成繁体（「這不是真正的对话」）：目标是简体就整句转成简体
    static func normalize(_ text: String, to: Locale.Language) -> String {
        guard to.languageCode == .chinese, to.script == .hanSimplified else { return text }
        return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }
}
