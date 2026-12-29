import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 用苹果自带的 AI 模型（离线，要开 Apple 智能）给字幕改听错的字、翻译。
/// 模型会丢字、换说法，偶尔答非所问，所以每一行都要检查，不像话的不用
enum SubtitleAI {
    /// 问模型一次：规矩、内容 → 回答。测试时换成假的
    typealias Ask = @Sendable (_ rules: String, _ prompt: String) async throws -> String

    /// 一次问多少行：太多会漏行，太少没有上下文
    static let batchSize = 20

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            let m = SystemLanguageModel.default
            return m.isAvailable && m.supportedLanguages.contains { $0.languageCode == .chinese }
        }
        #endif
        return false
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    static let askModel: Ask = { rules, prompt in
        // 字幕里什么话都可能有，这里只是改写已有的文字，用宽松的那档，免得动不动就拒绝
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: rules)
        return try await session.respond(to: prompt, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 2000)).content
    }
    #endif

    // MARK: - 改错字、翻译

    /// 只改听错的同音字。没把握的、出错的那一批保持原样
    static func correct(_ texts: [String], title: String?, chinese: Bool, ask: Ask, progress: (Double) -> Void) async -> [String] {
        let rules = """
        你校对视频字幕。字幕来自语音识别，会有\(chinese ? "同音字" : "发音相近的单词")错误。只改听错的\(chinese ? "字" : "词")，不改说法、不润色、不增删内容、不合并行、不翻译。\
        没错的行原样输出。每行按「序号|文字」输出，行数和输入一样，不要解释。\
        \(title == nil ? "" : "标题里的写法是对的：字幕里跟标题读音一样、写法不一样的，改成标题的写法。")
        """
        let answers = await inBatches(texts, title: title, rules: rules, ask: ask, progress: progress)
        return zip(texts, answers).map { old, new in
            guard let new, isPlausibleFix(old, new, chinese: chinese) else { return old }
            return withEnding(of: old, new)
        }
    }

    /// 没翻出来的、不像译文的是 nil，让系统翻译补
    static func translate(_ texts: [String], title: String?, toChinese: Bool, ask: Ask, progress: (Double) -> Void) async -> [String?] {
        let rules = toChinese ? """
        你把英文视频字幕翻译成自然、口语化的简体中文字幕。结合上下文，意思要准，句子要短。每行按「序号|中文」输出，行数和输入一样，不要解释。
        """ : """
        你把中文视频字幕翻译成自然、口语化的英文字幕。结合上下文理解网络用语，意思要准，句子要短。每行按「序号|英文」输出，行数和输入一样，不要解释。
        """
        let to = toChinese ? CaptionDirection.enToZh.target : CaptionDirection.zhToEn.target
        let answers = await inBatches(texts, title: title, rules: rules, ask: ask, progress: progress)
        return zip(texts, answers).map { old, new in
            guard let new, isPlausibleTranslation(old, new, toChinese: toChinese) else { return nil }
            return AppleTranslationEngine.normalize(new, to: to)
        }
    }

    private static func inBatches(_ texts: [String], title: String?, rules: String, ask: Ask, progress: (Double) -> Void) async -> [String?] {
        var out: [String?] = [], failed = 0
        while out.count < texts.count {
            let batch = Array(texts[out.count..<min(out.count + batchSize, texts.count)])
            let head = title.map { "视频标题：\($0)\n" } ?? ""
            do {
                out += parse(try await ask(rules, head + "字幕：\n" + numbered(batch)), count: batch.count)
            } catch {
                failed += 1
                out += [String?](repeating: nil, count: batch.count)
            }
            progress(Double(out.count) / Double(texts.count))
        }
        if failed > 0 { knotLog("subtitles ai: \(failed) batches failed", level: "warn") }
        return out
    }

    // MARK: - 一来一回的格式

    static func numbered(_ texts: [String]) -> String {
        texts.enumerated().map { "\($0.offset + 1)|\($0.element)" }.joined(separator: "\n")
    }

    static func parse(_ answer: String, count: Int) -> [String?] {
        var out = [String?](repeating: nil, count: count)
        for line in answer.split(whereSeparator: \.isNewline) {
            guard let bar = line.firstIndex(where: { $0 == "|" || $0 == "｜" }),
                  let n = Int(line[..<bar].trimmingCharacters(in: .whitespaces)), (1...max(1, count)).contains(n), n <= count else { continue }
            let text = line[line.index(after: bar)...].trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { out[n - 1] = text }
        }
        return out
    }

    // MARK: - 检查

    /// 中文：字数一样，换掉的字读音要一样或相近（听错只会错成同音字）；英文：只能有小改动
    static func isPlausibleFix(_ old: String, _ new: String, chinese: Bool) -> Bool {
        let a = letters(old), b = letters(new)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if chinese { return a.count == b.count && zip(a, b).allSatisfy { $0 == $1 || sound($0) == sound($1) } }
        return distance(a, b) * 4 <= a.count
    }

    static func isPlausibleTranslation(_ old: String, _ new: String, toChinese: Bool) -> Bool {
        let hasHan = new.contains(where: isHan)
        // 人名、「OK」这类短的可以不翻
        if toChinese { guard hasHan || old.split(separator: " ").count <= 2 else { return false } }
        else { guard !hasHan else { return false } }
        return width(new) <= width(old) * 4 + 12
    }

    private static func letters(_ s: String) -> [Character] { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    private static func isHan(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x3400...0x9FFF).contains($0.value) } ?? false }
    private static func width(_ s: String) -> Double { s.reduce(0) { $0 + (isHan($1) ? 1 : 0.5) } }

    /// 不带声调的拼音，平翘舌、前后鼻音当成一样（识别常混）
    private static func sound(_ c: Character) -> String {
        guard isHan(c), let p = String(c).applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) else { return String(c) }
        var s = p.lowercased()
        for (from, to) in [("zh", "z"), ("ch", "c"), ("sh", "s")] where s.hasPrefix(from) { s = to + s.dropFirst(2) }
        if s.hasSuffix("ng") { s.removeLast() }
        return s
    }

    /// 改了几个字母
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in a.indices {
            var diagonal = row[0]
            row[0] = i + 1
            for j in b.indices {
                let next = min(row[j + 1] + 1, row[j] + 1, diagonal + (a[i] == b[j] ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[b.count]
    }

    /// 模型爱在句尾加句号：标点跟原来的一样
    private static func withEnding(of old: String, _ new: String) -> String {
        func isMark(_ c: Character) -> Bool { !c.isLetter && !c.isNumber }
        let ending = String(old.reversed().prefix(while: isMark).reversed())
        return String(new.reversed().drop(while: isMark).reversed()) + ending
    }

    // MARK: - 标题

    /// 文件名里常有正确的写法（比如人名），告诉模型；相机、录屏自动起的名字没有用
    static func title(of url: URL) -> String? {
        let stem = url.deletingPathExtension().lastPathComponent
        let auto = #"^(img|vid|dsc|dji|gopr|mvi|pxl|wechat|mmexport|screen ?recording|录屏|屏幕录制|knot)([ _-]|\d|$)"#
        guard stem.range(of: auto, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        // 「上传版」「final」「v2」「(1)」：跟内容无关，留着模型反而改不出错字
        let version = #"^((上传|加长|最终|完整|横屏|竖屏|字幕|修改|精简|高清|无字幕)(版|用)?|成片|导出|副本|final|copy|export|v?\d+|[(（]\d+[)）])$"#
        let text = stem.split { $0.isWhitespace || "_-—.".contains($0) }.map(String.init)
            .filter { $0.range(of: version, options: [.regularExpression, .caseInsensitive]) == nil }.joined(separator: " ")
        // 汉字两个、字母四个以上才像标题
        let meaning = text.reduce(0) { $0 + (isHan($1) ? 2 : $1.isLetter ? 1 : 0) }
        return meaning >= 4 ? text : nil
    }
}
