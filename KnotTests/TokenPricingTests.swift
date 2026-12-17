import Testing
import Foundation
@testable import Knot

/// 按 Anthropic、OpenAI 官方标价估算「相当于 API 多少钱」
struct TokenPricingTests {
    func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-9 } ?? false }

    /// Claude：输入、输出、5 分钟写缓存、1 小时写缓存、读缓存各按各的价（Opus 5.5：4 / 20 / 5 / 8 / 0.2）
    @Test func claudeRates() {
        let m = 1_000_000
        let u = TokenPricing.Usage(input: m, output: m, write5m: m, write1h: m, read: m)
        #expect(near(TokenPricing.cost(u, model: "claude-opus-5-5"), 37.2))
        #expect(near(TokenPricing.cost(TokenPricing.Usage(output: m), model: "claude-sonnet-5-5"), 10))
        #expect(near(TokenPricing.cost(TokenPricing.Usage(read: m), model: "claude-fable-5-2"), 0.2))
    }

    /// Haiku 5.5：一次请求的提示（输入＋读写缓存）超过 10 万 token，整条按高一档的价
    @Test func haikuLongPrompt() {
        #expect(near(TokenPricing.cost(.init(input: 1_000, read: 99_000), model: "claude-haiku-5-5"), (1_000 * 0.1 + 99_000 * 0.01) / 1e6))
        #expect(near(TokenPricing.cost(.init(input: 1_000, read: 100_000), model: "claude-haiku-5-5"), (1_000 * 0.5 + 100_000 * 0.05) / 1e6))
    }

    /// Codex：OpenAI 标价，写缓存按 30 分钟档；一次请求超过 27.2 万 token 按长上下文价
    @Test func codexRates() {
        let u = TokenPricing.Usage(input: 30_000, output: 10_000, write5m: 10_000, read: 60_000)
        #expect(near(TokenPricing.cost(u, model: "gpt-6.3-astra"), (30_000 * 8 + 10_000 * 40 + 10_000 * 10 + 60_000 * 0.4) / 1e6))
        let long = TokenPricing.Usage(input: 300_000, output: 1_000)
        #expect(near(TokenPricing.cost(long, model: "gpt-6.2-sol"), (300_000 * 4 + 1_000 * 15) / 1e6))
        #expect(near(TokenPricing.cost(.init(output: 1_000_000), model: "gpt-6-luna"), 0.5))
    }

    /// 没有价格的模型不估价，不瞎算
    @Test func unknownModel() {
        #expect(TokenPricing.cost(.init(input: 100), model: "claude-unknown-9") == nil)
        #expect(TokenPricing.cost(.init(input: 100), model: "?") == nil)
    }

    /// 金额写法：100 以下两位小数，以上取整、带千分位
    @Test func moneyText() {
        #expect(TokenPricing.text(0.4234) == "$0.42")
        #expect(TokenPricing.text(12.7) == "$12.70")
        #expect(TokenPricing.text(325.45) == "$325")
        #expect(TokenPricing.text(1234.5) == "$1,235")
    }

    /// Claude 记录：按 cache_creation 里的 5 分钟 / 1 小时分开算；没有分档的都按 5 分钟
    @Test func claudeLineCost() throws {
        let cal = Calendar(identifier: .gregorian)
        let day = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!
        let split = #"{"type":"assistant","timestamp":"2026-12-16T04:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":2,"cache_creation_input_tokens":100,"cache_read_input_tokens":1000,"output_tokens":10,"cache_creation":{"ephemeral_5m_input_tokens":40,"ephemeral_1h_input_tokens":60}}}}"#
        let plain = #"{"type":"assistant","timestamp":"2026-12-16T04:00:00.000Z","requestId":"r2","message":{"id":"m2","model":"claude-opus-5-5","usage":{"input_tokens":2,"cache_creation_input_tokens":100,"cache_read_input_tokens":1000,"output_tokens":10}}}"#
        var seen = Set<String>()
        let a = try #require(AIQuota.claudeLine(Substring(split), day: day, calendar: cal, seen: &seen))
        #expect(a.tokens == 1112)
        #expect(near(a.cost, (2 * 4 + 10 * 20 + 40 * 5 + 60 * 8 + 1000 * 0.2) / 1e6))
        let b = try #require(AIQuota.claudeLine(Substring(plain), day: day, calendar: cal, seen: &seen))
        #expect(near(b.cost, (2 * 4 + 10 * 20 + 100 * 5 + 1000 * 0.2) / 1e6))
    }

    /// Codex 记录：累计数逐项相减，cached 和写缓存从 input 里扣出来
    @Test func codexCumulativeCost() throws {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!
        func ev(_ ts: String, _ input: Int, _ cached: Int, _ write: Int, _ output: Int) -> String {
            #"{"timestamp":"\#(ts)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"cache_write_input_tokens":\#(write),"output_tokens":\#(output),"total_tokens":\#(input + output)}}}}"#
        }
        let log = [#"{"timestamp":"2026-12-16T01:00:00.000Z","type":"turn_context","payload":{"model":"gpt-6.3-astra"}}"#,
                   ev("2026-12-16T01:00:01.000Z", 10_000, 6_000, 1_000, 500),
                   ev("2026-12-16T01:00:02.000Z", 25_000, 18_000, 1_000, 900)].joined(separator: "\n") + "\n"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-price-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("s.jsonl")
        try log.write(to: f, atomically: true, encoding: .utf8)
        let s = try #require(TodayTokenCounter().count(claude: [], codex: [f], now: now, calendar: cal)["Codex"])
        // 第一次：未缓存 3000、读 6000、写 1000、输出 500；第二次增量：未缓存 3000、读 12000、写 0、输出 400
        let want = (6_000 * 8 + 18_000 * 0.4 + 1_000 * 10 + 900 * 40) / 1e6
        #expect(near(s.cost, want))
        #expect(near(s.models["gpt-6.3-astra"]?.cost, want))
        #expect(s.unpriced == 0)
    }
}

/// 详情和卡片右上角：显示「相当于 API 多少钱」
struct AIQuotaCostOutputTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func showsApiCost() {
        var t = AIQuota.TokenStats()
        t.tokens = 740_000_000; t.messages = 2800; t.cost = 325.45; t.unpriced = 3
        t.models = ["claude-opus-5-5": .init(tokens: 700_000_000, messages: 2500, cost: 312.33)]
        let u = AIQuota.Usage(windows: [.init(kind: .fiveHour, usedPercent: 10, resetsAt: nil)], updated: now)
        let out = AIQuota.output(claude: .ok(u), codex: .missing, now: now, tokens: ["Claude": t])
        #expect(out.trailing == "今 7.4 亿 · $325")
        let it = out.detail!.items[0]
        let cell = it.stats?.first { $0.title == "相当于 API" }
        #expect(cell?.value == "$325")
        #expect(cell?.sub?.contains("3 条") == true)   // 有没价格的模型，写明没算进去
        #expect(it.table?.columns == ["模型", "Tokens", "消息", "API 价格"])
        #expect(it.table?.rows.first == ["claude-opus-5-5", "7 亿", "2500", "$312"])
    }
}
