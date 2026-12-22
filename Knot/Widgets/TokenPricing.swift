import Foundation

/// 按官方 API 标价估算「这些 token 相当于 API 多少钱」（美元）。订阅不按这个收费，只是给个参照。
/// 价格抄自 Anthropic（platform.claude.com/docs/en/about-claude/pricing）和
/// OpenAI（developers.openai.com/api/docs/pricing）的标准档，2026-12-22；调价或加了新模型要跟着改，并把 revision 加 1。
enum TokenPricing {
    /// 价格表改过几次：存档里的金额是按旧表算的就重算一遍
    static let revision = 2

    /// 一条回复（一次请求）用了多少。input 是没走缓存的那部分
    struct Usage: Equatable, Sendable {
        var input = 0
        var output = 0
        /// Claude 的 5 分钟写缓存；Codex 的写缓存（OpenAI 的 30 分钟档）
        var write5m = 0
        /// Claude 的 1 小时写缓存
        var write1h = 0
        var read = 0
        /// 这次请求的提示有多长：决定按不按长上下文价
        var prompt: Int { input + write5m + write1h + read }
    }

    /// 每百万 token 的价格；有长上下文价的，提示超过 longAbove 整条按 long 算
    struct Rate {
        var input: Double, output: Double, write5m: Double, write1h: Double, read: Double
        var longAbove: Int? = nil
        var long: [Double]? = nil   // 同样顺序：输入、输出、短写缓存、长写缓存、读缓存
    }

    /// Claude：输入、输出、5 分钟写缓存、1 小时写缓存、读缓存
    static let claude: [String: Rate] = [
        "claude-fable-5-2": .init(input: 8, output: 40, write5m: 10, write1h: 16, read: 0.20),
        "claude-fable-5-1": .init(input: 10, output: 50, write5m: 12.5, write1h: 20, read: 0.25),
        "claude-fable-5": .init(input: 10, output: 50, write5m: 12.5, write1h: 20, read: 1),
        "claude-opus-5-6": .init(input: 4, output: 20, write5m: 5, write1h: 8, read: 0.20),
        "claude-opus-5-5": .init(input: 4, output: 20, write5m: 5, write1h: 8, read: 0.20),
        "claude-opus-5": .init(input: 5, output: 25, write5m: 6.25, write1h: 10, read: 0.50),
        "claude-opus-4-8": .init(input: 5, output: 25, write5m: 6.25, write1h: 10, read: 0.50),
        "claude-opus-4-7": .init(input: 5, output: 25, write5m: 6.25, write1h: 10, read: 0.50),
        "claude-opus-4-6": .init(input: 5, output: 25, write5m: 6.25, write1h: 10, read: 0.50),
        "claude-sonnet-5-6": .init(input: 2, output: 10, write5m: 2.5, write1h: 4, read: 0.10),
        "claude-sonnet-5-5": .init(input: 2, output: 10, write5m: 2.5, write1h: 4, read: 0.10),
        "claude-sonnet-5": .init(input: 2, output: 10, write5m: 2.5, write1h: 4, read: 0.20),
        "claude-sonnet-4-6": .init(input: 3, output: 15, write5m: 3.75, write1h: 6, read: 0.30),
        "claude-haiku-5-5": .init(input: 0.10, output: 0.50, write5m: 0.125, write1h: 0.20, read: 0.01,
                                  longAbove: 100_000, long: [0.50, 2.50, 0.625, 1, 0.05]),
        "claude-haiku-4-5": .init(input: 1, output: 5, write5m: 1.25, write1h: 2, read: 0.10),
    ]

    /// Codex（OpenAI）：输入、输出、30 分钟写缓存（放在 write5m）、读缓存；提示超过 27.2 万按长上下文价
    static let codex: [String: Rate] = [
        "gpt-6.3-astra": openai(8, 40, 10, 0.40, long: [16, 60, 20, 0.80]),
        "gpt-6.2-astra": openai(8, 40, 10, 0.40, long: [16, 60, 20, 0.80]),
        "gpt-6-astra": openai(10, 50, 12.5, 1, long: [20, 75, 25, 2]),
        "gpt-6.2-sol": openai(2, 10, 2.5, 0.10, long: [4, 15, 5, 0.20]),
        "gpt-6.1-sol": openai(2, 10, 2.5, 0.10, long: [4, 15, 5, 0.20]),
        "gpt-6-sol": openai(2, 10, 2.5, 0.20, long: [4, 15, 5, 0.40]),
        "gpt-6.1-terra": openai(1, 5, 1.25, 0.05, long: [2, 7.5, 2.5, 0.10]),
        "gpt-6-luna": openai(0.10, 0.50, 0.125, 0.01, long: [0.20, 0.75, 0.25, 0.02]),
    ]

    private static func openai(_ i: Double, _ o: Double, _ w: Double, _ r: Double, long l: [Double]) -> Rate {
        .init(input: i, output: o, write5m: w, write1h: w, read: r, longAbove: 272_000, long: [l[0], l[1], l[2], l[2], l[3]])
    }

    /// 模型名按最长前缀找价格（带日期、[1m] 这类后缀的变体也能对上）；找不到返回 nil。
    /// 后面跟的是小版本号（claude-opus-5 → claude-opus-5-9）说明是还没收录的新模型，不能按老型号的价算
    static func rate(for model: String) -> Rate? {
        let m = model.lowercased()
        let table = m.hasPrefix("claude") ? claude : codex
        func isVariant(_ key: String) -> Bool {
            if m == key || m.hasPrefix(key + "[") { return true }
            guard m.hasPrefix(key + "-") else { return false }
            let next = m.dropFirst(key.count + 1).prefix { $0 != "-" && $0 != "[" }
            return !(next.allSatisfy(\.isNumber) && next.count < 6)
        }
        return table.keys.filter(isVariant)
            .max { $0.count < $1.count }.flatMap { table[$0] }
    }

    static func cost(_ u: Usage, model: String) -> Double? {
        guard let r = rate(for: model) else { return nil }
        var p = [r.input, r.output, r.write5m, r.write1h, r.read]
        if let above = r.longAbove, let long = r.long, u.prompt > above { p = long }
        let parts = [u.input, u.output, u.write5m, u.write1h, u.read].map(Double.init)
        return zip(parts, p).reduce(0) { $0 + $1.0 * $1.1 } / 1_000_000
    }

    /// $0.42、$12.70、$325、$1,235
    static func text(_ usd: Double) -> String {
        if usd < 100 { return String(format: "$%.2f", usd) }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        return "$" + (f.string(from: NSNumber(value: usd.rounded())) ?? String(Int(usd.rounded())))
    }
}
