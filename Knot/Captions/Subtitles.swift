import Foundation
import NaturalLanguage

/// 视频转字幕里不碰系统接口的部分：把带时间的识别结果切成一句一句，写成 SRT
enum Subtitles {
    /// 识别器给的一小块文字（中文一个字、英文一个词）和它的起止时间（秒）
    struct Token: Equatable, Sendable {
        var text: String
        var start: Double
        var end: Double
    }

    struct Cue: Equatable, Sendable {
        var start: Double
        var end: Double
        var text: String
        var translated: String?
    }

    enum Content: String, CaseIterable, Identifiable, Sendable {
        case both, original, translated
        var id: String { rawValue }
        var title: String {
            switch self {
            case .both: String(localized: "中英双语")
            case .original: String(localized: "只要原文")
            case .translated: String(localized: "只要译文")
            }
        }
    }

    struct Options: Equatable, Sendable {
        /// 视频里说的是哪种语言（中译英 = 说中文）
        var direction: CaptionDirection
        var content: Content = .both
        /// 用系统的 AI 模型改错字、翻译；没有 Apple 智能的电脑上不起作用
        var ai = true

        /// 中文系统默认视频里说中文，其他默认说英文
        static func standard(preferred: [String] = Locale.preferredLanguages) -> Options {
            .init(direction: preferred.first?.hasPrefix("zh") == true ? .zhToEn : .enToZh)
        }
    }

    enum Failure: LocalizedError, Equatable {
        case noAudio, noSpeech, needsNewerSystem
        var errorDescription: String? {
            switch self {
            case .noAudio: String(localized: "这个视频没有声音")
            case .noSpeech: String(localized: "没听到说话，看看语言选对了没有")
            case .needsNewerSystem: String(localized: "视频转字幕需要 macOS 26 或更新")
            }
        }
    }

    /// 做到哪一步了（0～1）
    enum Step: Equatable, Sendable {
        case preparing, recognizing(Double), correcting(Double), translating(Double)
        var text: String {
            switch self {
            case .preparing: String(localized: "正在准备语音识别…")
            case .recognizing(let p): String(localized: "识别中 \(Int(p * 100))%")
            case .correcting(let p): String(localized: "改错字 \(Int(p * 100))%")
            case .translating(let p): String(localized: "翻译中 \(Int(p * 100))%")
            }
        }
    }

    // MARK: - 断句

    /// 一行最宽多少：汉字算 1，字母、数字、空格算半个。竖屏视频一行约 18 个汉字；英文一行约 64 个字母
    private static func maxWidth(chinese: Bool) -> Double { chinese ? 18 : 32 }
    /// 停顿多久就另起一句（秒）
    private static let pauseToBreak = 0.3

    /// 先按句末标点和停顿断开，还太长的再在逗号、停顿或词和词之间切
    static func cues(from tokens: [Token], chinese: Bool) -> [Cue] {
        var groups: [[Token]] = [], current: [Token] = []
        func flush() {
            if current.contains(where: { !isPunctuation($0.text) }) { groups.append(current) }
            current = []
        }
        for t in tokens where !t.text.isEmpty {
            // 标点跟着前一句走，不单独起一句
            if let last = current.last, !isPunctuation(t.text), pause(before: t, after: last) >= pauseToBreak { flush() }
            current.append(t)
            if endsSentence(t.text) { flush() }
        }
        flush()
        let limit = maxWidth(chinese: chinese)
        if chinese { groups = joinSingles(groups, limit: limit) }
        let cues = groups.flatMap { split($0, limit: limit) }.compactMap { cue($0, chinese: chinese) }
        return settle(cues)
    }

    /// 停顿处只剩一个字（「那……有没有」）：并到挨着的那句，不然一个字闪一行
    private static func joinSingles(_ groups: [[Token]], limit: Double) -> [[Token]] {
        func fits(_ a: [Token], _ b: [Token]) -> Bool {
            guard let last = a.last, let first = b.first, !endsSentence(last.text) else { return false }
            return pause(before: first, after: last) < 1 && width(a) + width(b) <= limit
        }
        var out: [[Token]] = []
        var i = 0
        while i < groups.count {
            let g = groups[i], next = i + 1 < groups.count ? groups[i + 1] : nil
            if width(g) <= 1 {
                // 哪边停顿短就并到哪边
                let before = out.last.flatMap { fits($0, g) ? pause(before: g[0], after: $0[$0.count - 1]) : nil } ?? .infinity
                let after = next.flatMap { fits(g, $0) ? pause(before: $0[0], after: g[g.count - 1]) : nil } ?? .infinity
                if after <= before, after < .infinity, let next { out.append(g + next); i += 2; continue }
                if before < .infinity { out[out.count - 1] += g; i += 1; continue }
            }
            out.append(g)
            i += 1
        }
        return out
    }

    /// 开口前停了多久。识别器把停顿算进后一个字的时长里，所以比正常说一个字长出来的部分就是停顿
    private static func pause(before t: Token, after last: Token) -> Double {
        let trailing = isPunctuation(last.text) ? max(0, last.end - last.start - 0.3) : 0
        return max(0, t.start - last.end) + (t.end - t.start - spoken(t)) + trailing
    }

    /// 这一小块正常要说多久：一个汉字约 0.3 秒以内，英文按字母数
    private static func spoken(_ t: Token) -> Double {
        let letters = t.text.filter { $0.isLetter || $0.isNumber }
        let usual = letters.contains(where: isHan) ? 0.3 * Double(max(1, letters.count)) : 0.25 + 0.07 * Double(letters.count)
        return min(t.end - t.start, usual)
    }

    private static func split(_ group: [Token], limit: Double) -> [[Token]] {
        let total = width(group)
        guard total > limit else { return [group] }
        let starts = wordStarts(group)
        var best: (index: Int, score: Double)?
        var left = 0.0
        for i in 1..<max(1, group.count) {
            left += width([group[i - 1]])
            guard !isPunctuation(group[i].text), starts.contains(i), min(left, total - left) >= limit / 6 else { continue }
            // 逗号最好，其次是停顿，都没有就尽量切在中间
            let comma = endsClause(group[i - 1].text) ? 1.0 : 0
            let score = comma + min(pause(before: group[i], after: group[i - 1]), 0.5) * 1.5 - abs(left - total / 2) / total * 1.5
            if best == nil || score > best!.score { best = (i, score) }
        }
        guard let best else { return [group] }
        return split(Array(group[..<best.index]), limit: limit) + split(Array(group[best.index...]), limit: limit)
    }

    /// 哪些 token 是一个词的开头（中文一个字一个 token，不能把「软件」切成两半）
    private static func wordStarts(_ group: [Token]) -> Set<Int> {
        let text = group.map(\.text).joined()
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var offsets = Set<Int>()
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            offsets.insert(text.utf16.distance(from: text.startIndex, to: range.lowerBound))
            return true
        }
        var result = Set<Int>(), offset = 0
        for (i, t) in group.enumerated() {
            let leading = t.text.prefix(while: \.isWhitespace).utf16.count   // 英文的词带着前面的空格
            if offsets.contains(offset + leading) { result.insert(i) }
            offset += t.text.utf16.count
        }
        return result
    }

    private static func cue(_ group: [Token], chinese: Bool) -> Cue? {
        let words = group.filter { !isPunctuation($0.text) }
        guard let first = words.first, let last = words.last else { return nil }
        let text = tidy(group.map(\.text).joined(), chinese: chinese)
        guard !text.isEmpty else { return nil }
        // 第一个字里含着停顿：等真的开口再出现
        return Cue(start: first.end - spoken(first), end: last.end, text: text)
    }

    /// 去掉标点前面和汉字之间的空格；中文句尾的逗号、句号不留（字幕的习惯），问号感叹号留着
    private static func tidy(_ s: String, chinese: Bool) -> String {
        var t = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" (?=[，。？！；：、,.?!;:])"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[\p{Han}，。？！；：、]) (?=[\p{Han}])"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if chinese {
            // 中英混排：英文两边空一格，数字两边不空
            t = t.replacingOccurrences(of: #"(?<=\p{Han})(?=[A-Za-z])|(?<=[A-Za-z])(?=\p{Han})"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"(?<=\p{Han}) (?=\d)|(?<=\d) (?=\p{Han})"#, with: "", options: .regularExpression)
        }
        if chinese { while let c = t.last, "，。、；：,.;:".contains(c) { t.removeLast() } }
        return t
    }

    /// 两句挨得很近就连上（不然会闪一下），太短的多停一会儿，都不能压到下一句
    private static func settle(_ cues: [Cue]) -> [Cue] {
        var out = cues
        for i in out.indices {
            let next = i + 1 < out.count ? out[i + 1].start : .infinity
            let wanted = max(out[i].end + 0.2, out[i].start + 0.8)
            out[i].end = next - out[i].end < 0.4 ? next : min(wanted, next)
            if out[i].end <= out[i].start { out[i].end = out[i].start + 0.05 }
        }
        return out
    }

    private static func isHan(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x3400...0x9FFF).contains($0.value) } ?? false }
    private static func isPunctuation(_ s: String) -> Bool { !s.contains { $0.isLetter || $0.isNumber } }
    private static func endsSentence(_ s: String) -> Bool { s.last.map { "。？！；?!;.".contains($0) } ?? false }
    private static func endsClause(_ s: String) -> Bool { s.last.map { "，、：,:".contains($0) } ?? false }
    private static func width(_ group: [Token]) -> Double {
        group.reduce(0) { sum, t in isPunctuation(t.text) ? sum : sum + t.text.reduce(0) { $0 + (isHan($1) ? 1 : 0.5) } }
    }

    // MARK: - SRT

    static func srt(_ cues: [Cue], content: Content) -> String {
        cues.enumerated().map { i, c in
            let lines: [String] = switch content {
            case .both: [c.text, c.translated].compactMap { $0 }
            case .original: [c.text]
            case .translated: [c.translated ?? c.text]
            }
            return "\(i + 1)\n\(time(c.start)) --> \(time(c.end))\n\(lines.joined(separator: "\n"))\n\n"
        }.joined()
    }

    private static func time(_ s: Double) -> String {
        let ms = Int((max(0, s) * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}
