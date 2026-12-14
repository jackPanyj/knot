import Testing
import Foundation
@testable import Knot

struct LanguageRouterTests {
    let zh = Locale.Language(identifier: "zh-Hans")
    let en = Locale.Language(identifier: "en")

    @Test func blankInputIsNotTranslatable() {
        #expect(!LanguageRouter.isTranslatable(""))
        #expect(!LanguageRouter.isTranslatable("  \n\t"))
        #expect(LanguageRouter.isTranslatable("hi"))
    }

    @Test func chineseGoesToEnglish() {
        let src = LanguageRouter.detect("今天天气很好，我们去公园散步吧。")
        #expect(LanguageRouter.target(for: src, override: nil).languageCode == en.languageCode)
    }

    @Test func englishGoesToChinese() {
        let src = LanguageRouter.detect("The weather is lovely today, let's take a walk.")
        #expect(LanguageRouter.target(for: src, override: nil) == zh)
    }

    @Test func japaneseGoesToChinese() {
        let src = LanguageRouter.detect("今日はとても良い天気ですね。散歩に行きましょう。")
        #expect(src?.languageCode == .japanese)
        #expect(LanguageRouter.target(for: src, override: nil) == zh)
    }

    @Test func overrideWins() {
        let src = LanguageRouter.detect("Hello there, how are you doing?")
        let ja = Locale.Language(identifier: "ja")
        #expect(LanguageRouter.target(for: src, override: ja) == ja)
    }

    @Test func singleWordDetection() {
        #expect(LanguageRouter.isSingleEnglishWord("serendipity"))
        #expect(LanguageRouter.isSingleEnglishWord("  Serendipity \n"))
        #expect(!LanguageRouter.isSingleEnglishWord("hello world"))
        #expect(!LanguageRouter.isSingleEnglishWord("你好"))
        #expect(!LanguageRouter.isSingleEnglishWord("x"))
    }
}
