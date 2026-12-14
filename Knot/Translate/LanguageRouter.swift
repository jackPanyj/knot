import Foundation
import NaturalLanguage

/// 判断原文语言、决定翻成什么
enum LanguageRouter {
    static let chinese = Locale.Language(identifier: "zh-Hans")
    static let english = Locale.Language(identifier: "en")

    static func isTranslatable(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func detect(_ text: String) -> Locale.Language? {
        // 三个词以内的纯 ASCII 文字按英文：系统识别对短词很不准（test 会判成法语）
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t.unicodeScalars.allSatisfy(\.isASCII), t.split(whereSeparator: \.isWhitespace).count <= 3,
           t.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) {
            return english
        }
        let r = NLLanguageRecognizer()
        r.processString(text)
        guard let lang = r.dominantLanguage, lang != .undetermined else { return nil }
        // 单字或简繁同形的词常被判成繁体：转成简体后一模一样，就没有繁体特有字，按简体算
        if lang == .traditionalChinese,
           let simplified = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false), simplified == text {
            return chinese
        }
        return Locale.Language(identifier: lang.rawValue)
    }

    /// 中文 → 英文，其余 → 简体中文；手动指定的优先
    static func target(for source: Locale.Language?, override: Locale.Language?) -> Locale.Language {
        if let override { return override }
        return source?.languageCode == .chinese ? english : chinese
    }

    static func isSingleEnglishWord(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...40).contains(t.count) else { return false }
        return t.unicodeScalars.allSatisfy { ($0.isASCII && CharacterSet.letters.contains($0)) || $0 == "-" || $0 == "'" }
    }
}
