import CoreServices
import Foundation

/// 一个英文单词的词典结果（Bob 那种：音标 + 按词性列的中文释义）
struct DictionaryEntry: Equatable, Sendable {
    struct Phonetic: Equatable, Sendable { var label: String; var ipa: String; var locale: String }
    struct Sense: Equatable, Sendable { var pos: String; var meanings: [String] }
    var word: String
    var phonetics: [Phonetic]
    var senses: [Sense]
}

/// 系统「词典」App 里的英汉词典（离线）。原文是一整段带例句的文字，这里只摘音标和每个词性的中文释义
enum DictionaryLookup {
    static func define(_ word: String) -> DictionaryEntry? {
        let range = CFRange(location: 0, length: (word as NSString).length)
        guard let def = DCSCopyTextDefinition(nil, word as CFString, range)?.takeRetainedValue() as String? else { return nil }
        return parse(def, word: word)
    }

    private static let posNames: [(String, String)] = [
        ("transitive verb", "vt."), ("intransitive verb", "vi."), ("plural noun", "n."), ("modal verb", "modal v."),
        ("auxiliary verb", "aux. v."), ("phrasal verb", "phr. v."), ("noun", "n."), ("verb", "v."), ("adjective", "adj."),
        ("adverb", "adv."), ("preposition", "prep."), ("conjunction", "conj."), ("pronoun", "pron."), ("interjection", "int."),
        ("exclamation", "int."), ("abbreviation", "abbr."), ("determiner", "det."), ("prefix", "pref."), ("suffix", "suf."),
    ]

    /// 原文形如「test | BrE tɛst, AmE tɛst | A. noun ① (…) 试验 shìyàn▸ 例句… B. transitive verb …」。词头对不上（比如查到的是中文词典）返回 nil
    static func parse(_ raw: String, word: String) -> DictionaryEntry? {
        let parts = raw.components(separatedBy: " | ")
        guard parts.count >= 3,
              parts[0].trimmingCharacters(in: .whitespaces).lowercased() == word.trimmingCharacters(in: .whitespaces).lowercased()
        else { return nil }
        let headword = parts[0].trimmingCharacters(in: .whitespaces)
        let phonetics = parsePhonetics(parts[1])
        let body = parts[2...].joined(separator: " | ")

        // 按「A. noun」「B. transitive verb」切段；只有一个词性时整段就是一段
        let marker = try! NSRegularExpression(pattern: #"(?:^|\s)[A-Z]\.\s"#)
        let ns = body as NSString
        var starts = marker.matches(in: body, range: NSRange(location: 0, length: ns.length)).map { $0.range.location + $0.range.length }
        if starts.isEmpty { starts = [0] }
        var senses: [DictionaryEntry.Sense] = []
        for (i, start) in starts.enumerated() {
            let end = i + 1 < starts.count ? marker.matches(in: body, range: NSRange(location: 0, length: ns.length))[i + 1].range.location : ns.length
            let segment = ns.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: .whitespaces)
            guard let (pos, name) = posNames.first(where: { segment.lowercased().hasPrefix($0.0) }) else { continue }
            let rest = String(segment.dropFirst(pos.count))
            let meanings = extractMeanings(rest)
            if !meanings.isEmpty { senses.append(.init(pos: name, meanings: meanings)) }
        }
        guard !senses.isEmpty else { return nil }
        return DictionaryEntry(word: headword, phonetics: phonetics, senses: senses)
    }

    /// 「BrE tɛst, AmE tɛst」→ 英 / 美；没有分英美就只出一个
    private static func parsePhonetics(_ s: String) -> [DictionaryEntry.Phonetic] {
        var out: [DictionaryEntry.Phonetic] = []
        for piece in s.components(separatedBy: ", ") {
            let p = piece.trimmingCharacters(in: .whitespaces)
            if p.hasPrefix("BrE ") { out.append(.init(label: String(localized: "英"), ipa: String(p.dropFirst(4)), locale: "en-GB")) }
            else if p.hasPrefix("AmE ") { out.append(.init(label: String(localized: "美"), ipa: String(p.dropFirst(4)), locale: "en-US")) }
        }
        if out.isEmpty, !s.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append(.init(label: "", ipa: s.trimmingCharacters(in: .whitespaces), locale: "en-US"))
        }
        return out
    }

    /// 每个义项（①②…）只取「▸」前面那部分，去掉英文说明括号和拼音，剩中文释义
    private static func extractMeanings(_ text: String) -> [String] {
        let senses = text.split(whereSeparator: { ("①"..."⑳").contains(String($0)) }).map(String.init)
        var out: [String] = []
        for sense in senses {
            let head = sense.components(separatedBy: "▸").first ?? ""
            let noParens = head.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
            for piece in noParens.components(separatedBy: CharacterSet(charactersIn: ";；")) {
                // 只留汉字和中文标点（拼音、英文标注都去掉）
                let cn = piece.replacingOccurrences(of: #"[^\p{Han}…／/、，·]"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/／、，· "))
                if !cn.isEmpty, !out.contains(cn) { out.append(cn) }
            }
        }
        return Array(out.prefix(8))
    }
}
