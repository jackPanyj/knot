import Testing
import Foundation
@testable import Knot

struct AmbiguousChineseTests {
    /// 单个汉字、简繁写法一样的词，识别器常判成繁体；没有繁体特有字时按简体
    @Test func sharedCharactersAreSimplified() {
        #expect(LanguageRouter.detect("跟")?.minimalIdentifier == "zh")
        #expect(LanguageRouter.detect("跟")?.script == .hanSimplified)
        #expect(LanguageRouter.detect("这个问题")?.script == .hanSimplified)
    }

    @Test func traditionalOnlyCharactersStayTraditional() {
        #expect(LanguageRouter.detect("這個問題很難處理，請幫我看看。")?.script == .hanTraditional)
    }
}

struct GoogleTranslateTests {
    @Test func requestUsesPostFormAndLanguageCodes() throws {
        let r = GoogleTranslateEngine.makeRequest(text: "跟 & 你", to: Locale.Language(identifier: "en"))
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString.contains("client=gtx") == true)
        #expect(r.url?.absoluteString.contains("tl=en") == true)
        #expect(r.url?.absoluteString.contains("sl=auto") == true)
        let body = String(decoding: try #require(r.httpBody), as: UTF8.self)
        #expect(body == "q=%E8%B7%9F%20%26%20%E4%BD%A0")
        #expect(GoogleTranslateEngine.code(Locale.Language(identifier: "zh-Hans")) == "zh-CN")
        #expect(GoogleTranslateEngine.code(Locale.Language(identifier: "zh-Hant")) == "zh-TW")
        #expect(GoogleTranslateEngine.code(Locale.Language(identifier: "ja")) == "ja")
    }

    @Test func parsesSentencesAndDictionary() throws {
        let json = #"{"sentences":[{"trans":"and","orig":"跟"}],"dict":[{"pos":"preposition","terms":["with"]},{"pos":"noun","terms":["follow","heel"]}]}"#
        #expect(try GoogleTranslateEngine.parse(Data(json.utf8)) == "and\n\nprep. with\nn. follow; heel")
        let multi = #"{"sentences":[{"trans":"敏捷的狐狸。","orig":"a"},{"trans":"速度很快。","orig":"b"},{"translit":"x"}]}"#
        #expect(try GoogleTranslateEngine.parse(Data(multi.utf8)) == "敏捷的狐狸。速度很快。")
    }

    @Test func badResponseThrows() {
        #expect(throws: (any Error).self) { try GoogleTranslateEngine.parse(Data("<html>".utf8)) }
    }
}

struct GoogleDefaultTests {
    @Test func defaultsIncludeGoogle() {
        #expect(TranslationServiceConfig.defaults.map(\.kind) == [.apple, .google, .ai])
    }

    /// 已经存过服务列表的老用户也补上 Google（只补一次，删掉后不再加回来）
    @MainActor
    @Test func migrationAddsGoogleOnce() throws {
        let d = UserDefaults(suiteName: "jt-google-\(UUID().uuidString)")!
        let old = [TranslationServiceConfig(kind: .apple, name: "系统翻译"), TranslationServiceConfig(kind: .claudeCLI, name: "Claude 订阅")]
        d.set(try JSONEncoder().encode(old), forKey: "translationServices")
        let s = AppSettings(defaults: d)
        #expect(s.translationServices.map(\.kind) == [.apple, .google, .ai])
        s.translationServices.removeAll { $0.kind == .google }
        let again = AppSettings(defaults: d)
        #expect(again.translationServices.map(\.kind) == [.apple, .ai])
    }
}
