import Testing
import Foundation
@testable import Knot

/// 用苹果自带的 AI 模型给字幕改错字、翻译：模型说的话不能全信，这里管住它
struct SubtitleAITests {
    // MARK: 一来一回的格式

    @Test func numbersLines() {
        #expect(SubtitleAI.numbered(["你好", "再见"]) == "1|你好\n2|再见")
    }

    /// 漏了的行、多出来的话、全角竖线都要扛得住
    @Test func parsesAnswers() {
        #expect(SubtitleAI.parse("1|Hi\n\n 3 ｜ Bye | now \n以上是译文\n9|多出来的\n2|", count: 3) == ["Hi", nil, "Bye | now"])
        #expect(SubtitleAI.parse("", count: 2) == [nil, nil])
    }

    // MARK: 改错字只认同音字

    @Test(arguments: [("想学做饭的来找阿奇", "想学做饭的来找阿棋"), ("火后要小", "火候要小"), ("在说一遍", "再说一遍。"), ("他很沉着", "他很成着")])
    func acceptsSoundalikes(_ from: String, _ to: String) {
        #expect(SubtitleAI.isPlausibleFix(from, to, chinese: true))
    }

    /// 丢字、加字、换说法、答非所问都不要
    @Test(arguments: [("想学做饭的来找阿奇", "想学做饭来找阿奇"), ("我今天做炒饭", "我今天去买菜"), ("水开了", "水开了呢"), ("那", "好的，我来校对"), ("你好", "")])
    func rejectsRewrites(_ from: String, _ to: String) {
        #expect(!SubtitleAI.isPlausibleFix(from, to, chinese: true))
    }

    @Test func englishFixes() {
        #expect(SubtitleAI.isPlausibleFix("Let's circle back on there plan", "Let's circle back on their plan", chinese: false))
        #expect(!SubtitleAI.isPlausibleFix("Honestly, the numbers don't add up.", "The figures are wrong, to be honest.", chinese: false))
    }

    // MARK: 译文

    @Test func checksTranslations() {
        #expect(SubtitleAI.isPlausibleTranslation("水开了", "Water is boiling", toChinese: false))
        #expect(!SubtitleAI.isPlausibleTranslation("水开了", "水开了", toChinese: false))
        #expect(SubtitleAI.isPlausibleTranslation("The numbers don't add up.", "这些数字对不上", toChinese: true))
        #expect(!SubtitleAI.isPlausibleTranslation("The numbers don't add up.", "The numbers are wrong.", toChinese: true))
        #expect(SubtitleAI.isPlausibleTranslation("OK", "OK", toChinese: true))
        #expect(!SubtitleAI.isPlausibleTranslation("水开了", String(repeating: "Sure, here is the translation. ", count: 6), toChinese: false))
    }

    // MARK: 标题

    /// 文件名里常有正确的写法（「阿棋」）；「上传版」这类词会让模型改不出错字，要去掉；相机、录屏自动起的名字没有用
    @Test(arguments: [("阿棋_上传版.mov", "阿棋"), ("周末做饭_加长版_上传用.mp4", "周末做饭"), ("阳台种菜 2.mp4", "阳台种菜"), ("My Trip final v2.mov", "My Trip"), ("最终版.mp4", nil), ("IMG_2041.MOV", nil), ("20261228_101010.mp4", nil),
                      ("录屏 2026-12-28 10.10.10.mp4", nil), ("Screen Recording 2026-12-28 at 10.10.10.mov", nil), ("a1.mp4", nil)] as [(String, String?)])
    func titles(_ file: String, _ title: String?) {
        #expect(SubtitleAI.title(of: URL(fileURLWithPath: "/v/" + file)) == title)
    }

    // MARK: 分批

    private actor Log { var prompts: [String] = []; func add(_ s: String) -> Int { prompts.append(s); return prompts.count } }

    /// 分批问，进度走到 1；离谱的改动、出错的那一批都保持原样
    @Test func correctsInBatches() async {
        let texts = (0..<45).map { _ in "来找阿奇" }
        let log = Log(), seen = Progress()
        let out = await SubtitleAI.correct(texts, title: "阿棋", chinese: true, ask: { _, prompt in
            let n = await log.add(prompt)
            if n == 2 { throw CancellationError() }
            return "1|来找阿棋\n2|换个说法吧朋友\n3|来找阿棋"
        }) { seen.add($0) }
        #expect(await log.prompts.count == 3)
        #expect(await log.prompts.allSatisfy { $0.contains("阿棋") && $0.contains("1|来找阿奇") })
        #expect(out.count == 45)
        #expect(Array(out[0..<4]) == ["来找阿棋", "来找阿奇", "来找阿棋", "来找阿奇"])
        #expect(out[20..<40].allSatisfy { $0 == "来找阿奇" })
        #expect(out[40] == "来找阿棋")
        #expect(seen.values.last == 1 && seen.values == seen.values.sorted())
    }

    /// 没翻出来的留空，交给系统翻译补
    @Test func translatesAndLeavesGaps() async {
        let out = await SubtitleAI.translate(["水开了", "我自己尝一口", "那"], title: nil, toChinese: false, ask: { _, _ in "1|Water is boiling\n2|我自己尝一口\n3|Well" }) { _ in }
        #expect(out == ["Water is boiling", nil, "Well"])
    }

    /// 译成中文时统一成简体
    @Test func simplifiesChinese() async {
        let out = await SubtitleAI.translate(["This isn't a real conversation."], title: nil, toChinese: true, ask: { _, _ in "1|這不是真正的对话" }) { _ in }
        #expect(out == ["这不是真正的对话"])
    }

    private final class Progress: @unchecked Sendable { var values: [Double] = []; func add(_ v: Double) { values.append(v) } }

    // MARK: 真的模型

    /// 标题里写着「阿棋」，听成「阿奇」的要改过来，译文是英文
    @Test(.enabled("苹果智能没开或模型没下好") { SubtitleAI.isAvailable })
    func realModelFixesByTitle() async throws {
        guard #available(macOS 26, *) else { return }
        let texts = ["大家好我是阿奇", "今天教你们三个做饭的小技巧", "第一个是切洋葱不流泪", "想看更多的关注阿奇"]
        let fixed = await SubtitleAI.correct(texts, title: SubtitleAI.title(of: URL(fileURLWithPath: "/v/阿棋_上传版.mov")), chinese: true, ask: SubtitleAI.askModel) { _ in }
        #expect(fixed.count == 4 && fixed[3].contains("阿棋"))
        let en = await SubtitleAI.translate(fixed, title: SubtitleAI.title(of: URL(fileURLWithPath: "/v/阿棋_上传版.mov")), toChinese: false, ask: SubtitleAI.askModel) { _ in }
        #expect(en.compactMap { $0 }.count >= 3)
    }
}

struct CaptionTranslationQualityTests {
    /// 高质量模式英译中更顺；中译英会把网络用语直译（「做牛马」→ cow or horse），不用
    @Test func onlyEnglishToChinese() {
        let en = Locale.Language(identifier: "en"), zh = Locale.Language(identifier: "zh-Hans")
        #expect(AppleTranslationEngine.prefersHighFidelity(from: en, to: zh))
        #expect(!AppleTranslationEngine.prefersHighFidelity(from: zh, to: en))
    }
}
