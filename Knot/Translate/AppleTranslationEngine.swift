import Foundation
import Translation

/// 系统自带翻译：离线、免费；语言包要先在系统设置里下载
struct AppleTranslationEngine: TranslationEngine {
    /// 实时字幕用：英译中换成系统的高质量模式
    var forCaptions = false

    /// 高质量模式（macOS 26.4，靠 Apple 智能的模型，没有时系统自己退回普通模式）英译中更顺，一句约 0.35 秒。
    /// 中译英不用：会把网络用语直译，「做牛马」翻成 cow or horse
    static func prefersHighFidelity(from: Locale.Language, to: Locale.Language) -> Bool {
        from.languageCode == .english && to.languageCode == .chinese
    }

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
            let session: TranslationSession
            if #available(macOS 26.4, *), forCaptions, Self.prefersHighFidelity(from: source, to: to) {
                session = TranslationSession(installedSource: source, target: to, preferredStrategy: .highFidelity)
            } else {
                session = TranslationSession(installedSource: source, target: to)
            }
            return Self.normalize(try await session.translate(text).targetText, to: to)
        }
    }

    /// 一次翻很多句（字幕文件）：共用一个会话，分批翻好报进度。语言包要先装好
    @available(macOS 26, *)
    static func translateAll(_ texts: [String], from: Locale.Language, to: Locale.Language, progress: (Double) -> Void) async throws -> [String] {
        let session = TranslationSession(installedSource: from, target: to)
        var out: [String] = []
        while out.count < texts.count {
            let batch = texts[out.count..<min(out.count + 40, texts.count)].map { TranslationSession.Request(sourceText: $0) }
            let done = try await session.translations(from: batch)
            guard done.count == batch.count else { throw TranslationError.service(String(localized: "系统翻译没有返回全部结果")) }
            out += done.map { normalize($0.targetText, to: to) }
            progress(Double(out.count) / Double(texts.count))
        }
        return out
    }

    /// 系统翻译偶尔把几个字翻成繁体（「這不是真正的对话」）：目标是简体就整句转成简体
    static func normalize(_ text: String, to: Locale.Language) -> String {
        guard to.languageCode == .chinese, to.script == .hanSimplified else { return text }
        return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }
}
