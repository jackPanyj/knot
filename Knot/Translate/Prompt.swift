import Foundation

enum Prompt {
    static func languageName(_ lang: Locale.Language) -> String {
        switch lang.minimalIdentifier {
        case "zh", "zh-Hans": return "Simplified Chinese"
        case "zh-Hant", "zh-TW": return "Traditional Chinese"
        default: return Locale(identifier: "en").localizedString(forIdentifier: lang.minimalIdentifier) ?? lang.minimalIdentifier
        }
    }

    static func system(to lang: Locale.Language) -> String {
        """
        You are a translation engine. Translate the user's text into \(languageName(lang)). \
        Output only the translation, with no explanations, notes, quotes or preamble. \
        Keep the original line breaks, list markers, code and formatting. \
        If the text is already in \(languageName(lang)), output it unchanged.
        """
    }
}
