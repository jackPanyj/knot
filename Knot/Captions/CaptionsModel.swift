import Foundation

/// 字幕方向：听哪种语言、翻成哪种。自动：用中文模型听（实测英文也能转成字，英文模型听中文是乱码），每句再看是中文还是英文
enum CaptionDirection: String, CaseIterable {
    case auto, enToZh, zhToEn

    static let english = Locale.Language(identifier: "en")
    static let chinese = Locale.Language(identifier: "zh-Hans")

    var speechLocale: Locale {
        switch self {
        case .enToZh: Locale(identifier: "en_US")
        case .auto, .zhToEn: Locale(identifier: "zh_CN")
        }
    }
    /// 固定方向的源语言（自动时按内容，见 languages(for:)）
    var source: Locale.Language { self == .enToZh ? Self.english : Self.chinese }
    var target: Locale.Language { self == .enToZh ? Self.chinese : Self.english }

    /// 这一句从哪种翻到哪种
    func languages(for text: String) -> (source: Locale.Language, target: Locale.Language) {
        switch self {
        case .enToZh: (Self.english, Self.chinese)
        case .zhToEn: (Self.chinese, Self.english)
        case .auto: Self.looksChinese(text) ? (Self.chinese, Self.english) : (Self.english, Self.chinese)
        }
    }

    /// 汉字占字母和汉字的三成以上就算中文（中文里夹几个英文词还是中文）
    static func looksChinese(_ text: String) -> Bool {
        var han = 0, latin = 0
        for u in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(u.value) || (0x3400...0x4DBF).contains(u.value) { han += 1 }
            else if u.properties.isAlphabetic { latin += 1 }
        }
        guard han + latin > 0 else { return false }
        // 一个汉字顶一个英文单词（约 4 个字母）
        return Double(han) >= Double(latin) / 4 * 0.6
    }

    /// 一行字幕最长多少字：中文识别中途几乎不带逗号，30 字约 6 秒；英文按句子来
    func maxLineLength(for text: String) -> Int {
        switch self {
        case .enToZh: 160
        case .zhToEn: 30
        case .auto: Self.looksChinese(text) ? 30 : 160
        }
    }
    var maxLineLength: Int { maxLineLength(for: "") }

    /// 「我」那一路：和对方相反；自动还是自动
    var toggled: CaptionDirection {
        switch self {
        case .auto: .auto
        case .enToZh: .zhToEn
        case .zhToEn: .enToZh
        }
    }
    /// 点标签切到下一个
    var next: CaptionDirection {
        switch self {
        case .auto: .enToZh
        case .enToZh: .zhToEn
        case .zhToEn: .auto
        }
    }
    var label: String {
        switch self {
        case .auto: String(localized: "自动 中⇄EN")
        case .enToZh: "EN → 中"
        case .zhToEn: "中 → EN"
        }
    }
}

/// 会议字幕显示的内容：最近的字幕行（原文 + 译文，标明是谁说的），加上每个人还在说的半句
@MainActor
final class CaptionsModel: ObservableObject {
    /// 对方：电脑里播放的声音；我：麦克风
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

    /// 一个人的识别流：还没说完的半句、这一段里已经定下来的部分、半句的实时译文
    private struct Stream {
        var partial = ""
        var committed = ""
        var partialTranslation: String?
        var translationSource = ""
    }

    @Published private(set) var lines: [Line] = []
    @Published private var streams: [Speaker: Stream] = [:]
    /// 出错或状态提示（比如还没听到声音）
    @Published var status: String?
    /// 麦克风开着（我说的话也出字幕）
    @Published var micOn = false
    /// 换方向就清掉旧字幕
    @Published var direction: CaptionDirection = .auto {
        didSet { if direction != oldValue { lines = []; streams = [:] } }
    }
    private let maxLines: Int

    init(maxLines: Int = 50) { self.maxLines = maxLines }

    func partial(_ speaker: Speaker) -> String { streams[speaker]?.partial ?? "" }
    func partialTranslation(_ speaker: Speaker) -> String? { streams[speaker]?.partialTranslation }
    /// 对方的半句（旧接口）
    var partial: String { partial(.them) }
    var partialTranslation: String? { partialTranslation(.them) }
    var hasAnyPartial: Bool { streams.values.contains { !$0.partial.isEmpty } }

    /// 识别结果进来：完整的句子马上变成字幕行（不等整段说完），返回新行的 id，好把译文对上
    @discardableResult
    func apply(_ text: String, isFinal: Bool, speaker: Speaker = .them) -> [UUID] {
        var st = streams[speaker] ?? Stream()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = Self.dropCommitted(st.committed, from: t)
        let d = speaker.direction(for: direction)
        var pieces = CaptionSplitter.split(pending) { d.maxLineLength(for: $0) }
        if isFinal {
            st.partial = ""
            st.committed = ""
        } else {
            // 最后一块可能还没说完，留着当半句；前面的都是完整的句子或攒够长度的
            st.partial = pieces.popLast() ?? ""
            st.committed += pieces.joined()
        }
        // 半句的译文只在半句还是那句（或说得更长了）时保留
        if st.partial.isEmpty || !st.partial.hasPrefix(st.translationSource) {
            st.partialTranslation = nil
            st.translationSource = ""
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
        let rest = text.hasPrefix(committed) ? text.dropFirst(committed.count) : text.dropFirst(min(committed.count, text.count))
        return String(rest).trimmingCharacters(in: .whitespaces)
    }

    /// 半句译文回来了：原文已经对不上（定下来了、换句了）就丢掉
    func setPartialTranslation(_ text: String, source: String, speaker: Speaker = .them) {
        guard var st = streams[speaker], !source.isEmpty, !st.partial.isEmpty, st.partial.hasPrefix(source) else { return }
        st.partialTranslation = text
        st.translationSource = source
        streams[speaker] = st
    }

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
    }
}

/// 把识别出的一大段拆成一句一句：先按句末标点，太长的再在逗号处切，没有逗号就按长度硬切
enum CaptionSplitter {
    static let sentenceEnds: Set<Character> = ["。", "？", "！", "；", "?", "!", ";"]
    static let softBreaks: Set<Character> = ["，", "、", ",", "：", ":"]

    static func split(_ text: String, maxLength: Int) -> [String] { split(text) { _ in maxLength } }

    /// 每句按自己的内容决定最长多少字（自动模式下中英文句子混在同一段）
    static func split(_ text: String, maxLength: (String) -> Int) -> [String] {
        var sentences: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if sentenceEnds.contains(ch) { sentences.append(current); current = "" }
        }
        if !current.isEmpty { sentences.append(current) }
        return sentences.flatMap { breakLong($0, maxLength: maxLength($0)) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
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
