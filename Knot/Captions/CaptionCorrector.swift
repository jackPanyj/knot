import Foundation

/// AI 纠错：识别出的句子连同前面几句上下文发给 AI，按会议语境改掉认错的字（多是技术词的同音字），顺便给出更好的译文
enum CaptionCorrector {
    struct Fix: Equatable, Sendable {
        var fixed: String
        var translation: String
    }

    static func system(direction: CaptionDirection) -> String {
        let target = direction == .enToZh ? "Simplified Chinese" : "English"
        return """
        You fix live speech-recognition captions from a work meeting (often software and tech topics) and translate them.
        The recognizer often mishears technical terms, product names and people's names as common words that sound alike \
        (e.g. 燃量→容量, 无线扩→无限扩, 门档→文档, 连调→联调). Using the context, fix only clear recognition mistakes; \
        keep the speaker's wording, fillers and meaning otherwise. If a line is fine, return it unchanged.
        Then translate each fixed line into natural \(target).
        Reply with only a JSON array, one object per numbered line: [{"i": 1, "fixed": "...", "translation": "..."}]
        """
    }

    static func prompt(context: [String], lines: [String], direction: CaptionDirection) -> String {
        var s = ""
        if !context.isEmpty {
            s += "Earlier in the meeting (context only, do not return these):\n" + context.joined(separator: "\n") + "\n\n"
        }
        s += "Lines to fix and translate:\n"
        s += lines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return s
    }

    /// 解析 AI 的回复：取出第一段 JSON 数组；编号对不上的丢掉。返回 [第几句(0 起): 结果]
    static func parse(_ reply: String, count: Int) -> [Int: Fix] {
        guard let start = reply.firstIndex(of: "["), let end = reply.lastIndex(of: "]"), start < end,
              let data = String(reply[start...end]).data(using: .utf8),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [:] }
        var out: [Int: Fix] = [:]
        for item in items {
            guard let i = (item["i"] as? Int) ?? (item["i"] as? String).flatMap(Int.init), (1...count).contains(i),
                  let fixed = item["fixed"] as? String, let tr = item["translation"] as? String,
                  !fixed.isEmpty, !tr.isEmpty else { continue }
            out[i - 1] = Fix(fixed: fixed, translation: tr)
        }
        return out
    }

    /// 用哪个 AI：翻译设置里的 AI 服务优先（开没开都算），其次启动器「问 AI」用的
    @MainActor
    static func pick(settings: AppSettings) -> (provider: AIProvider, model: String)? {
        if let s = settings.translationServices.first(where: { $0.kind == .ai && $0.providerID != nil }),
           let p = settings.provider(s.providerID), let m = s.model ?? p.models.first, !m.isEmpty {
            return (p, m)
        }
        if let ref = settings.quickAIModel, let p = settings.provider(ref.providerID) { return (p, ref.model) }
        return nil
    }
}
