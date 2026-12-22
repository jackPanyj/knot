import Foundation

/// 字幕方向：听哪种语言、翻成哪种（英译中、中译英两档，点标签切换）
enum CaptionDirection: String, CaseIterable {
    case enToZh, zhToEn

    static let english = Locale.Language(identifier: "en")
    static let chinese = Locale.Language(identifier: "zh-Hans")

    var speechLocale: Locale { self == .enToZh ? Locale(identifier: "en_US") : Locale(identifier: "zh_CN") }
    var source: Locale.Language { self == .enToZh ? Self.english : Self.chinese }
    var target: Locale.Language { self == .enToZh ? Self.chinese : Self.english }

    /// 汉字占字母和汉字的三成以上就算中文（中文里夹几个英文词还是中文）
    static func looksChinese(_ text: String) -> Bool {
        var han = 0, latin = 0
        for u in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(u.value) || (0x3400...0x4DBF).contains(u.value) { han += 1 }
            else if u.properties.isAlphabetic { latin += 1 }
        }
        guard han + latin > 0 else { return false }
        return Double(han) >= Double(latin) / 4 * 0.6   // 一个汉字顶一个英文单词（约 4 个字母）
    }

    /// 一行字幕最长多少字：中文识别中途几乎不带逗号，30 字约 6 秒；英文按句子来
    var maxLineLength: Int { self == .zhToEn ? 30 : 160 }

    /// 另一档；「我」那一路用和对方相反的方向
    var toggled: CaptionDirection { self == .enToZh ? .zhToEn : .enToZh }
    var label: String { self == .enToZh ? "EN → 中" : "中 → EN" }
}

/// 双语字幕显示的内容：最近的字幕行（原文 + 译文，标明是谁说的），加上每个人还在说的半句
@MainActor
final class CaptionsModel: ObservableObject {
    /// 对方：电脑里播放的声音；我：麦克风（第一版没开放「翻译我说的」，留着以后用）
    enum Speaker: Hashable {
        case them, me
        /// 我说的语言和对方相反：对方说英文，我说中文翻成英文
        func direction(for base: CaptionDirection) -> CaptionDirection { self == .me ? base.toggled : base }
    }

    struct Line: Identifiable, Equatable {
        let id: UUID
        let original: String
        var translated: String?
        var speaker: Speaker = .them
    }

    /// 一个人的识别流：还没说完的半句、这一段里已经定下来的部分
    private struct Stream {
        var partial = ""
        var committed = ""
    }

    @Published private(set) var lines: [Line] = []
    @Published private var streams: [Speaker: Stream] = [:]
    /// 字幕条开着没有。关掉后窗口只是藏起来（留着下次用），内容要撤掉，不然里面的动画会一直在后台重画
    @Published var isShown = false
    /// 出错或状态提示（比如还没听到声音）
    @Published var status: String?
    /// 这个方向的系统翻译语言包还没下载：字幕条上给下载按钮，句子只显示原文
    @Published var needsLanguagePack = false
    /// 还没翻译的句子（语言包下好后补翻）
    var untranslated: [Line] { lines.filter { $0.translated == nil } }
    /// 换方向就清掉旧字幕
    @Published var direction: CaptionDirection = .enToZh {
        didSet { if direction != oldValue { lines = []; streams = [:]; needsLanguagePack = false } }
    }
    private let maxLines: Int

    init(maxLines: Int = 50) { self.maxLines = maxLines }

    func partial(_ speaker: Speaker) -> String { streams[speaker]?.partial ?? "" }
    /// 对方的半句（旧接口）
    var partial: String { partial(.them) }
    var hasAnyPartial: Bool { streams.values.contains { !$0.partial.isEmpty } }

    /// 识别结果进来：完整的句子马上变成字幕行（不等整段说完），返回新行的 id，好把译文对上
    @discardableResult
    func apply(_ text: String, isFinal: Bool, speaker: Speaker = .them) -> [UUID] {
        var st = streams[speaker] ?? Stream()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = Self.dropCommitted(st.committed, from: t)
        var pieces = CaptionSplitter.split(pending, maxLength: speaker.direction(for: direction).maxLineLength)
        if isFinal {
            st.partial = ""
            st.committed = ""
        } else {
            // 最后一块可能还没说完，留着当半句；前面的都是完整的句子或攒够长度的
            st.partial = pieces.popLast() ?? ""
            // 记原文（带空格），下次才对得上开头；拼起来的句子少了空格，会按字数错位、多出上一句的尾巴
            if !pieces.isEmpty {
                st.committed = t.range(of: st.partial, options: .backwards).map { String(t[..<$0.lowerBound]) } ?? t
            }
        }
        streams[speaker] = st
        guard !pieces.isEmpty else { return [] }
        let added = pieces.map { Line(id: UUID(), original: $0, speaker: speaker) }
        lines.append(contentsOf: added)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        status = nil
        return added.map(\.id)
    }

    /// 去掉已经定下来的开头；识别中途改了前面的字，就按字数跳过
    private static func dropCommitted(_ committed: String, from text: String) -> String {
        guard !committed.isEmpty else { return text }
        var rest = text.dropFirst(min(committed.count, text.count))
        // 切在一个英文单词中间：剩下的半个单词（连同标点）属于上一句
        if !text.hasPrefix(committed), let before = text.prefix(committed.count).last, isLatin(before), let next = rest.first, isLatin(next) {
            rest = rest.drop(while: isLatin)
            rest = rest.drop { CaptionSplitter.sentenceEnds.contains($0) || CaptionSplitter.softBreaks.contains($0) || $0 == "." }
        }
        return String(rest).trimmingCharacters(in: .whitespaces)
    }

    private static func isLatin(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber || c == "'") }

    /// 某个人停了（比如关了麦克风）：清掉他的半句
    func clear(_ speaker: Speaker) { streams[speaker] = nil }

    func line(_ id: UUID) -> Line? { lines.first { $0.id == id } }

    func setTranslation(_ id: UUID, _ text: String) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[i].translated = text
    }

    func reset() {
        lines = []
        streams = [:]
        status = nil
        needsLanguagePack = false
    }
}

/// 把识别出的一大段拆成一句一句：先按句末标点，太长的再在逗号处切，没有逗号就按长度硬切
enum CaptionSplitter {
    static let sentenceEnds: Set<Character> = ["。", "？", "！", "；", "?", "!", ";"]
    static let softBreaks: Set<Character> = ["，", "、", ",", "：", ":"]

    static func split(_ text: String, maxLength: Int) -> [String] { split(text) { _ in maxLength } }

    /// 每句按自己的内容决定最长多少字
    static func split(_ text: String, maxLength: (String) -> Int) -> [String] {
        var sentences: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if sentenceEnds.contains(ch) { sentences.append(current); current = "" }
        }
        if !current.isEmpty { sentences.append(current) }
        return sentences.flatMap { breakLong($0, maxLength: maxLength($0)) }
            .map(tidy)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }   // 只剩标点的不算一行
    }

    /// 去掉断句后留在开头的空格、逗号、顿号，以及识别器在接着说的那段开头加的「...」
    private static let leadingJunk: Set<Character> = [".", "…", "。"]

    private static func tidy(_ s: String) -> String {
        var t = Substring(s.trimmingCharacters(in: .whitespaces))
        while let c = t.first, c.isWhitespace || softBreaks.contains(c) || leadingJunk.contains(c) { t = t.dropFirst() }
        return String(t)
    }

    private static func breakLong(_ s: String, maxLength: Int) -> [String] {
        var rest = Substring(s)
        var out: [String] = []
        while rest.count > maxLength {
            let head = rest.prefix(maxLength)
            // 尽量在后半截的逗号处切
            if let cut = head.lastIndex(where: { softBreaks.contains($0) }), head.distance(from: head.startIndex, to: cut) >= maxLength / 3 {
                let end = rest.index(after: cut)
                out.append(String(rest[..<end]))
                rest = rest[end...]
            } else {
                out.append(String(head))
                rest = rest.dropFirst(maxLength)
            }
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }
}

/// 什么时候让识别器把正在说的这句定下来：够长了，并且碰到短暂的安静或文字一阵子没变。
/// 识别器自己要等明显的停顿才定句，连着说就一直攒；主动在停顿处定句，断句更自然、译文也更早出来。
enum CutPolicy {
    /// held：这半句说了多久；quiet：最近连续安静多久；stalled：文字多久没变（秒）
    static func shouldCut(text: String, held: Double, quiet: Double, stalled: Double) -> Bool {
        let long = CaptionDirection.looksChinese(text) ? text.count >= 24 : text.split(separator: " ").count >= 10
        guard long else { return false }
        let pauseNeeded = held >= 8 ? 0.15 : 0.3
        if quiet >= pauseNeeded { return true }
        return stalled >= (held >= 8 ? 0.6 : 1.2)
    }
}
