import Testing
@testable import Knot

struct FuzzyMatcherTests {
    @Test func prefixBeatsSubsequence() throws {
        let prefix = try #require(FuzzyMatcher.score(query: "sa", candidate: "Safari"))
        let sub = try #require(FuzzyMatcher.score(query: "sa", candidate: "Messages App"))
        #expect(prefix > sub)
    }

    @Test func wordStartBeatsSubsequence() throws {
        let word = try #require(FuzzyMatcher.score(query: "st", candidate: "System Settings"))
        let wordStart = try #require(FuzzyMatcher.score(query: "se", candidate: "System Settings"))
        let sub = try #require(FuzzyMatcher.score(query: "ye", candidate: "System Settings"))
        #expect(wordStart > sub)
        #expect(word > 0)
    }

    @Test func exactBeatsPrefix() throws {
        #expect(try #require(FuzzyMatcher.score(query: "notes", candidate: "Notes")) > (try #require(FuzzyMatcher.score(query: "note", candidate: "Notes"))))
    }

    @Test func caseInsensitive() {
        #expect(FuzzyMatcher.score(query: "SAF", candidate: "safari") != nil)
    }

    @Test func noMatchIsNil() {
        #expect(FuzzyMatcher.score(query: "xyz", candidate: "Safari") == nil)
        #expect(FuzzyMatcher.score(query: "", candidate: "Safari") == nil)
    }

    @Test func chinesePinyin() {
        let p = FuzzyMatcher.pinyin("备忘录")
        #expect(p.full == "beiwanglu")
        #expect(p.initials == "bwl")
        let q = FuzzyMatcher.pinyin("系统设置")
        #expect(q.initials == "xtsz")
    }

    @Test func chineseByInitialsAndFull() {
        let keys = AppEntry.keys(name: "备忘录", fileName: "Notes")
        #expect(keys.contains("bwl"))
        #expect(keys.contains("beiwanglu"))
        #expect(keys.contains("Notes"))
        #expect(AppEntry.bestScore(query: "bwl", keys: keys) != nil)
        #expect(AppEntry.bestScore(query: "notes", keys: keys) != nil)
        #expect(AppEntry.bestScore(query: "备忘", keys: keys) != nil)
    }
}
