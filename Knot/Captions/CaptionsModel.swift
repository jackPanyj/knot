import Foundation

/// 字幕方向：听哪种语言、翻成哪种
enum CaptionDirection: String, CaseIterable {
    case enToZh, zhToEn

    var speechLocale: Locale {
        switch self {
        case .enToZh: Locale(identifier: "en_US")
        case .zhToEn: Locale(identifier: "zh_CN")
        }
    }
    var source: Locale.Language {
        switch self {
        case .enToZh: Locale.Language(identifier: "en")
        case .zhToEn: Locale.Language(identifier: "zh-Hans")
        }
    }
    var target: Locale.Language {
        switch self {
        case .enToZh: Locale.Language(identifier: "zh-Hans")
        case .zhToEn: Locale.Language(identifier: "en")
        }
    }
    /// 一行字幕最长多少字：中文识别要等停顿才给一整段，太长就拆
    var maxLineLength: Int { self == .zhToEn ? 30 : 160 }   // 中文识别中途几乎不带逗号，30 字约 6 秒
    var toggled: CaptionDirection { self == .enToZh ? .zhToEn : .enToZh }
}

/// 会议字幕显示的内容：最近几句（英文 + 中文译文），加上还在说的半句
@MainActor
final class CaptionsModel: ObservableObject {
    struct Line: Identifiable, Equatable {
        let id: UUID
        let original: String
        var translated: String?
    }

    @Published private(set) var lines: [Line] = []
    /// 还没说完的半句（只有英文）
    @Published private(set) var partial = ""
    /// 半句的实时译文（像 YouTube 自动翻译字幕，会跟着跳）；对应的是哪段原文
    @Published private(set) var partialTranslation: String?
    private var partialTranslationSource = ""
    /// 出错或状态提示（比如还没听到声音）
    @Published var status: String?
    /// 换方向就清掉旧字幕
    @Published var direction: CaptionDirection = .enToZh {
        didSet { if direction != oldValue { lines = []; partial = ""; committed = ""; clearPartialTranslation() } }
    }
    private let maxLines: Int

    init(maxLines: Int = 50) { self.maxLines = maxLines }

    /// 这一段里已经定下来变成字幕行的部分（识别要等停顿才给整段，不能干等）
    private var committed = ""

    /// 识别结果进来：完整的句子马上变成字幕行（不等整段说完），返回新行的 id，好把译文对上
    @discardableResult
    func apply(_ text: String, isFinal: Bool) -> [UUID] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = Self.dropCommitted(committed, from: t)
        var pieces = CaptionSplitter.split(pending, maxLength: direction.maxLineLength)
        if isFinal {
            partial = ""
            committed = ""
        } else {
            // 最后一块可能还没说完，留着当半句；前面的都是完整的句子或攒够长度的
            partial = pieces.popLast() ?? ""
            committed += pieces.joined()
        }
        // 半句的译文只在半句还是那句（或说得更长了）时保留
        if partial.isEmpty || !partial.hasPrefix(partialTranslationSource) { clearPartialTranslation() }
        guard !pieces.isEmpty else { return [] }
        let added = pieces.map { Line(id: UUID(), original: $0) }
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
    func setPartialTranslation(_ text: String, source: String) {
        guard !source.isEmpty, !partial.isEmpty, partial.hasPrefix(source) else { return }
        partialTranslation = text
        partialTranslationSource = source
    }

    private func clearPartialTranslation() {
        partialTranslation = nil
        partialTranslationSource = ""
    }

    func line(_ id: UUID) -> Line? { lines.first { $0.id == id } }

    func setTranslation(_ id: UUID, _ text: String) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[i].translated = text
    }

    func reset() {
        lines = []
        partial = ""
        committed = ""
        clearPartialTranslation()
        status = nil
    }
}

/// 把识别出的一大段拆成一句一句：先按句末标点，太长的再在逗号处切，没有逗号就按长度硬切
enum CaptionSplitter {
    static let sentenceEnds: Set<Character> = ["。", "？", "！", "；", "?", "!", ";"]
    static let softBreaks: Set<Character> = ["，", "、", ",", "：", ":"]

    static func split(_ text: String, maxLength: Int) -> [String] {
        var sentences: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if sentenceEnds.contains(ch) { sentences.append(current); current = "" }
        }
        if !current.isEmpty { sentences.append(current) }
        return sentences.flatMap { breakLong($0, maxLength: maxLength) }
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
