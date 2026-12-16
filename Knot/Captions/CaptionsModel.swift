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
    var maxLineLength: Int { self == .zhToEn ? 40 : 160 }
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
    /// 出错或状态提示（比如还没听到声音）
    @Published var status: String?
    /// 换方向就清掉旧字幕
    @Published var direction: CaptionDirection = .enToZh {
        didSet { if direction != oldValue { lines = []; partial = "" } }
    }
    private let maxLines: Int

    init(maxLines: Int = 50) { self.maxLines = maxLines }

    /// 识别结果进来：说完的一段按句子拆成几行，返回这几行的 id，好把译文对上
    @discardableResult
    func apply(_ text: String, isFinal: Bool) -> [UUID] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isFinal else { partial = t; return [] }
        partial = ""
        let added = CaptionSplitter.split(t, maxLength: direction.maxLineLength).map { Line(id: UUID(), original: $0) }
        guard !added.isEmpty else { return [] }
        lines.append(contentsOf: added)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        status = nil
        return added.map(\.id)
    }

    func line(_ id: UUID) -> Line? { lines.first { $0.id == id } }

    func setTranslation(_ id: UUID, _ text: String) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[i].translated = text
    }

    func reset() {
        lines = []
        partial = ""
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
