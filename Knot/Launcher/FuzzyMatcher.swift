import Foundation

/// 启动器的模糊匹配：完全相等 > 前缀 > 单词开头 > 单词首字母 > 子序列
enum FuzzyMatcher {
    static func score(query: String, candidate: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let c = candidate.lowercased()
        guard !q.isEmpty, !c.isEmpty else { return nil }
        if c == q { return 1000 }
        if c.hasPrefix(q) { return 800 - min(c.count - q.count, 100) }
        let words = c.split(whereSeparator: { " -_.".contains($0) }).map(String.init)
        if let i = words.firstIndex(where: { $0.hasPrefix(q) }) { return 600 - min(i * 10, 90) }
        if words.count > 1, String(words.compactMap(\.first)).hasPrefix(q) { return 500 }
        // 子序列：字符按顺序出现，跨度越小越好
        var first: String.Index?
        var idx = c.startIndex
        for ch in q {
            guard let found = c[idx...].firstIndex(of: ch) else { return nil }
            if first == nil { first = found }
            idx = c.index(after: found)
        }
        let span = c.distance(from: first ?? c.startIndex, to: idx)
        return max(300 - span, 1)
    }

    /// 中文 → 拼音全拼（无空格）和每个字的首字母
    static func pinyin(_ s: String) -> (full: String, initials: String) {
        let m = NSMutableString(string: s)
        CFStringTransform(m, nil, kCFStringTransformToLatin, false)
        CFStringTransform(m, nil, kCFStringTransformStripDiacritics, false)
        let syllables = (m as String).lowercased().split(whereSeparator: { $0 == " " || $0 == "-" })
        return (syllables.joined(), String(syllables.compactMap(\.first)))
    }

    /// 常见多音字 → 各个读音的同音字（只有一个读音的）。系统转拼音经常挑错读音（音乐 → yinle、重启 → zhongqi），
    /// 把字换成同音字再转，就能得到另外的读法
    private static let homophones: [Character: [Character]] = [
        "乐": ["月", "勒"], "重": ["虫", "众"], "长": ["常", "掌"], "茄": ["切"], "行": ["航", "形"], "藏": ["葬", "仓"],
        "调": ["掉", "条"], "率": ["律", "帅"], "会": ["汇", "快"], "参": ["餐", "深"], "传": ["船", "赚"], "弹": ["谈", "但"],
        "还": ["孩", "环"], "朝": ["潮", "招"], "都": ["兜", "督"], "觉": ["决", "叫"], "校": ["笑", "叫"], "地": ["弟"],
        "模": ["摸", "母"], "省": ["生"], "厦": ["夏", "煞"], "区": ["驱"],
    ]

    /// 多音字换成同音字后的各种写法（含原文），最多 8 种
    static func readings(_ s: String) -> [String] {
        var out = [""]
        for ch in s {
            let options = [ch] + (homophones[ch] ?? [])
            // 种类太多就不再分叉，后面的字只用原来的
            out = out.count * options.count <= 8 ? out.flatMap { p in options.map { p + String($0) } } : out.map { $0 + String(ch) }
        }
        return out
    }

    static func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }
}
