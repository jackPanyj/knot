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

    /// 识别结果进来：说完一句返回它的 id，好把译文对上
    @discardableResult
    func apply(_ text: String, isFinal: Bool) -> UUID? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isFinal else { partial = t; return nil }
        partial = ""
        guard !t.isEmpty else { return nil }
        let line = Line(id: UUID(), original: t)
        lines.append(line)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        status = nil
        return line.id
    }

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
