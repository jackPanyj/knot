import Testing
import Foundation
@testable import Knot

struct ShortEnglishDetectionTests {
    /// 系统识别把很短的英文判成法语等，导致系统翻译去找 fr→zh 语言包
    @Test func shortAsciiIsEnglish() {
        for w in ["test", "hello", "run", "pull request", "git rebase"] {
            #expect(LanguageRouter.detect(w)?.languageCode == .english, "\(w)")
        }
    }

    @Test func longerOrAccentedTextStillDetected() {
        #expect(LanguageRouter.detect("Ça va très bien aujourd'hui, merci beaucoup")?.languageCode == .french)
        #expect(LanguageRouter.detect("测试")?.languageCode == .chinese)
    }
}

struct DictionaryEntryParseTests {
    let test = "test | BrE tɛst, AmE tɛst | A. noun ① (examination, trial) 试验 shìyàn▸ to carry out a test 进行试验▸ a field test 现场试验 ② (evaluation of knowledge, skill) 测验 cèyàn▸ to take a test 参加测验 ③ (medical) 检查 jiǎnchá; 化验 huàyàn▸ an eye test 视力检查 B. transitive verb ① (try out) 试验 shìyàn▸ to test sth on sb 在某人身上试验某物 ② (examine) 测试 cèshì C. intransitive verb 接受测验 jiēshòu cèyàn"
    let apple = "apple | BrE ˈapl, AmE ˈæp(ə)l | noun (fruit) 苹果 píngguǒ; (tree) 苹果树 píngguǒ shù▸ the apple of sb's eye figurative 掌上明珠"

    @Test func parsesPhoneticsAndSenses() {
        let e = DictionaryLookup.parse(test, word: "test")
        #expect(e?.word == "test")
        #expect(e?.phonetics.map(\.label) == ["英", "美"])
        #expect(e?.phonetics.map(\.ipa) == ["tɛst", "tɛst"])
        #expect(e?.senses.map(\.pos) == ["n.", "vt.", "vi."])
        #expect(e?.senses[0].meanings == ["试验", "测验", "检查", "化验"])
        #expect(e?.senses[1].meanings == ["试验", "测试"])
        #expect(e?.senses[2].meanings == ["接受测验"])
    }

    @Test func singlePosWithoutNumbers() {
        let e = DictionaryLookup.parse(apple, word: "Apple")
        #expect(e?.phonetics.map(\.ipa) == ["ˈapl", "ˈæp(ə)l"])
        #expect(e?.senses.count == 1)
        #expect(e?.senses[0].pos == "n.")
        #expect(e?.senses[0].meanings == ["苹果", "苹果树"])
    }

    /// 系统先查到的是中文词典（run → 瞤 rún）：词头对不上，不显示
    @Test func rejectsOtherHeadword() {
        #expect(DictionaryLookup.parse("瞤 rún （瞤）〈文〉①动 眼皮跳动。 ②动 肌肉抽搐。", word: "run") == nil)
        #expect(DictionaryLookup.parse(test, word: "tests") == nil)
    }
}

struct GoogleRetryTests {
    final class Calls: @unchecked Sendable { var n = 0 }

    /// 限流一次就自动再试一次
    @Test func retriesOnceOn429() async throws {
        let calls = Calls()
        let req = URLRequest(url: URL(string: "https://example.com")!)
        let data = try await GoogleTranslateEngine.fetch(req, retryDelay: .zero) { r in
            calls.n += 1
            let code = calls.n == 1 ? 429 : 200
            return (Data("ok".utf8), HTTPURLResponse(url: r.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        #expect(calls.n == 2)
        #expect(String(data: data, encoding: .utf8) == "ok")
    }

    @Test func givesUpAfterSecond429() async {
        let calls = Calls()
        let req = URLRequest(url: URL(string: "https://example.com")!)
        await #expect(throws: TranslationError.self) {
            _ = try await GoogleTranslateEngine.fetch(req, retryDelay: .zero) { r in
                calls.n += 1
                return (Data(), HTTPURLResponse(url: r.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!)
            }
        }
        #expect(calls.n == 2)
    }
}
