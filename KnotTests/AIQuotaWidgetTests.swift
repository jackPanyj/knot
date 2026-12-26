import Testing
import Foundation
@testable import Knot

/// AI 额度小组件：Claude Code 和 Codex 的 5 小时、每周额度用了多少
struct AIQuotaParsingTests {
    /// Codex：会话记录里最后一条带 rate_limits 的
    @Test func parsesLatestCodexRateLimits() throws {
        let log = """
        {"timestamp":"2026-12-16T03:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":1.0,"window_minutes":300,"resets_at":1797410522},"secondary":{"used_percent":0.0,"window_minutes":10080,"resets_at":1797997322}}}}
        {"timestamp":"2026-12-16T03:10:00.000Z","type":"response_item","payload":{"type":"message"}}
        {"timestamp":"2026-12-16T04:21:33.553Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":11.0,"window_minutes":300,"resets_at":1797410522},"secondary":{"used_percent":2.0,"window_minutes":10080,"resets_at":1797997322}}}}
        """
        let q = try #require(AIQuota.parseCodex(log))
        #expect(q.windows.map(\.kind) == [.fiveHour, .weekly])
        #expect(q.windows[0].usedPercent == 11)
        #expect(q.windows[1].usedPercent == 2)
        #expect(q.windows[0].resetsAt == Date(timeIntervalSince1970: 1797410522))
        #expect(q.updated == ISO8601DateFormatter.withFraction.date(from: "2026-12-16T04:21:33.553Z"))
    }

    @Test func codexWithoutRateLimitsIsNil() {
        #expect(AIQuota.parseCodex(#"{"type":"response_item","payload":{}}"#) == nil)
    }

    /// Claude：用量接口的 five_hour / seven_day
    @Test func parsesClaudeUsage() throws {
        let json = #"{"five_hour":{"utilization":31.0,"resets_at":"2026-12-16T04:59:59.693956+00:00"},"seven_day":{"utilization":51.0,"resets_at":"2026-12-17T23:59:59.693974+00:00"},"seven_day_opus":null}"#
        let q = try #require(AIQuota.parseClaude(Data(json.utf8), now: Date(timeIntervalSince1970: 0)))
        #expect(q.windows.map(\.kind) == [.fiveHour, .weekly])
        #expect(q.windows[0].usedPercent == 31)
        #expect(q.windows[1].usedPercent == 51)
        #expect(q.windows[0].resetsAt != nil)
    }

    /// 新版接口有 limits 列表：session、weekly_all，还有按模型单独算的 weekly_scoped（如 Fable）；meter 是官方的提醒阈值
    @Test func parsesClaudeLimitsList() throws {
        let json = #"{"five_hour":{"utilization":82.0,"resets_at":"2026-12-17T11:10:00+00:00"},"seven_day":{"utilization":76.0,"resets_at":"2026-12-18T00:00:00+00:00"},"limits":[{"kind":"session","percent":82,"percent_precise":81.6,"resets_at":"2026-12-17T11:10:00+00:00","scope":null},{"kind":"weekly_all","percent":76,"percent_precise":75.2,"resets_at":"2026-12-18T00:00:00+00:00","scope":null},{"kind":"weekly_scoped","percent":0,"percent_precise":0.0,"resets_at":"2026-12-18T00:00:00+00:00","scope":{"model":{"id":null,"display_name":"Fable"},"surface":null}},{"kind":"something_new","percent":5}],"meter":{"show_from":70.0,"warning":75.0,"critical":90.0}}"#
        let q = try #require(AIQuota.parseClaude(Data(json.utf8), now: Date(timeIntervalSince1970: 0)))
        #expect(q.windows.map(\.kind) == [.fiveHour, .weekly, .weekly])
        #expect(q.windows.map(\.scope) == [nil, nil, "Fable"])
        #expect(q.windows.map(\.usedPercent) == [81.6, 75.2, 0])
        #expect(q.warning == 75 && q.critical == 90)
    }

    /// 凭证里的 access token 和过期时间
    @Test func readsClaudeCredential() {
        let raw = #"{"claudeAiOauth":{"accessToken":"tok","expiresAt":1797423733905}}"#
        let c = AIQuota.claudeCredential(raw)
        #expect(c?.token == "tok")
        #expect(c?.expires == Date(timeIntervalSince1970: 1797423733.905))
        #expect(AIQuota.claudeCredential("not json") == nil)
    }
}

struct AIQuotaOutputTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func q(_ used: [Double], resetIn: [TimeInterval]) -> AIQuota.Usage {
        AIQuota.Usage(windows: [
            .init(kind: .fiveHour, usedPercent: used[0], resetsAt: now.addingTimeInterval(resetIn[0])),
            .init(kind: .weekly, usedPercent: used[1], resetsAt: now.addingTimeInterval(resetIn[1])),
        ], updated: now)
    }

    /// 每家一页：标题是名字、右上角是套餐；两行是 5 小时和本周。和 claude.ai 一样显示已用多少：值是已用百分比、进度条是已用比例、小字是重置时间
    @Test func onePagePerProvider() {
        var claude = q([31, 51], resetIn: [3600, 86400 * 2]); claude.plan = "Team 5x"
        var codex = q([11, 2], resetIn: [7200, 86400 * 6]); codex.plan = "Plus"
        let out = AIQuota.output(claude: .ok(claude), codex: .ok(codex), now: now)
        #expect(out.pages.map(\.title) == ["Claude", "Codex"])
        #expect(out.pages.map(\.value) == ["Team 5x", "Plus"])
        let rows = out.pages[0].rows ?? []
        #expect(rows.map(\.label) == ["5 小时", "本周"])
        #expect(rows[0].value == "31%")
        #expect(rows[0].progress == 0.31)
        #expect(rows[0].detail == "1 小时 0 分后")
        #expect(rows[1].value == "51%")
        #expect(rows[0].tint == nil)
        // 详情里两个额度分开列，写明「已用」
        #expect(out.detail?.items.map(\.title) == ["Claude", "Codex"])
        #expect(out.detail?.items[0].stats?.map(\.title) == ["5 小时", "本周"])
        #expect(out.detail?.items[0].stats?.first?.value == "已用 31%")
    }

    /// 用得多了变色：默认用到 75% 橙色、90% 红色；Claude 接口给了阈值就照它的
    @Test func tintsWhenHigh() {
        let rows = AIQuota.output(claude: .ok(q([80, 95], resetIn: [600, 600])), codex: .missing, now: now).pages[0].rows ?? []
        #expect(rows[0].tint == "orange")
        #expect(rows[1].tint == "red")
        var custom = q([60, 85], resetIn: [600, 600]); custom.warning = 50; custom.critical = 80
        let r2 = AIQuota.output(claude: .ok(custom), codex: .missing, now: now).pages[0].rows ?? []
        #expect(r2.map(\.tint) == ["orange", "red"])
    }

    /// 过了重置时间的窗口（Codex 的记录可能是昨天的）：按已用 0 算，小字写「已重置」
    @Test func expiredWindowCountsAsUnused() {
        let rows = AIQuota.output(claude: .missing, codex: .ok(q([17, 13], resetIn: [-600, 86400])), now: now).pages[0].rows ?? []
        #expect(rows[0].value == "0%")
        #expect(rows[0].progress == 0)
        #expect(rows[0].detail == "已重置")
        #expect(rows[1].value == "13%")
    }

    /// 按模型单独算的每周额度（如 Fable）：卡片上用过才显示，详情里一直列出
    @Test func scopedWeeklyLimits() {
        func usage(_ fable: Double) -> AIQuota.Usage {
            var u = q([82, 76], resetIn: [600, 86400])
            u.windows.append(.init(kind: .weekly, usedPercent: fable, resetsAt: now.addingTimeInterval(86400), scope: "Fable"))
            return u
        }
        let idle = AIQuota.output(claude: .ok(usage(0)), codex: .missing, now: now)
        #expect(idle.pages[0].rows?.map(\.label) == ["5 小时", "本周"])
        #expect(idle.detail?.items[0].stats?.map(\.title) == ["5 小时", "本周", "本周 · Fable"])
        let used = AIQuota.output(claude: .ok(usage(12)), codex: .missing, now: now)
        #expect(used.pages[0].rows?.map(\.label) == ["5 小时", "本周", "Fable"])
        #expect(used.pages[0].rows?.last?.value == "12%")
    }

    /// 没装的那家不显示；出错的那家一页只写原因
    @Test func missingAndErrors() {
        let out = AIQuota.output(claude: .failed("Claude Code 登录过期，打开 Claude Code 用一下就好"), codex: .missing, now: now)
        #expect(out.pages.map(\.title) == ["Claude"])
        #expect(out.pages[0].rows?.first?.detail?.contains("登录过期") == true)
        #expect(out.pages[0].rows?.first?.progress == nil)
    }

    /// 套餐名：Claude 的订阅类型＋倍数，Codex 的 plan_type
    @Test func planNames() {
        #expect(AIQuota.claudePlan(subscription: "team", tier: "default_claude_max_5x") == "Team 5x")
        #expect(AIQuota.claudePlan(subscription: "max", tier: "default_claude_max_20x") == "Max 20x")
        #expect(AIQuota.claudePlan(subscription: "pro", tier: nil) == "Pro")
        #expect(AIQuota.claudePlan(subscription: nil, tier: nil) == nil)
        #expect(AIQuota.parseCodex(#"{"timestamp":"2026-12-16T04:21:33.553Z","payload":{"rate_limits":{"primary":{"used_percent":1,"window_minutes":300,"resets_at":1},"plan_type":"plus"}}}"#)?.plan == "Plus")
    }

    /// 卡片圆环下面的短写法：不带「重置」两个字
    @Test func resetShortText() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        #expect(AIQuota.resetShort(now.addingTimeInterval(45 * 60), now: now, calendar: cal) == "45 分钟后")
        #expect(AIQuota.resetShort(now.addingTimeInterval(4 * 3600 + 53 * 60), now: now, calendar: cal) == "4 小时 53 分后")
        #expect(AIQuota.resetShort(now.addingTimeInterval(-60), now: now, calendar: cal) == "已重置")
        let far = AIQuota.resetShort(now.addingTimeInterval(3 * 86400), now: now, calendar: cal)
        #expect(far.hasPrefix("周") && !far.contains("重置"))
    }

    /// 重置时间：一天内说几小时几分后，超过一天说星期几几点
    @Test func resetText() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        #expect(AIQuota.resetText(now.addingTimeInterval(45 * 60), now: now, calendar: cal) == "45 分钟后重置")
        #expect(AIQuota.resetText(now.addingTimeInterval(2 * 3600 + 5 * 60), now: now, calendar: cal) == "2 小时 5 分后重置")
        #expect(AIQuota.resetText(now.addingTimeInterval(-60), now: now, calendar: cal) == "已重置")
        let far = AIQuota.resetText(now.addingTimeInterval(3 * 86400), now: now, calendar: cal)
        #expect(far.hasPrefix("周") && far.hasSuffix("重置"))
    }
}

/// 首页：装了 Claude Code 或 Codex 的，第一次自动放上这张卡；移除过就不再加回来
struct AIQuotaLayoutTests {
    @Test func autoAddsOnce() {
        let id = BuiltinWidget.aiQuota.id
        let r = WidgetLayout.resolve(saved: ["builtin.system"], known: [], plugins: [], autoAdd: [id])
        #expect(r.layout == ["builtin.system", id])
        #expect(r.known.contains(id))
        let again = WidgetLayout.resolve(saved: ["builtin.system"], known: r.known, plugins: [], autoAdd: [id])
        #expect(again.layout == ["builtin.system"])   // 用户移除过：不再加回来
    }
}

/// 今天用了多少 token（和 tokscale 一样，缓存读写也算）
struct AIQuotaTokenTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    let day = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!   // 上海 12:00

    /// Claude：今天的回复加总，同一条回复重复出现只算一次，昨天的不算
    @Test func claudeTodayDedupes() {
        let u = #""usage":{"input_tokens":2,"cache_creation_input_tokens":100,"cache_read_input_tokens":1000,"output_tokens":10}"#
        let log = """
        {"type":"assistant","timestamp":"2026-12-16T01:00:00.000Z","requestId":"r1","message":{"id":"m1",\(u)}}
        {"type":"assistant","timestamp":"2026-12-16T01:00:01.000Z","requestId":"r1","message":{"id":"m1",\(u)}}
        {"type":"assistant","timestamp":"2026-12-16T02:00:00.000Z","requestId":"r2","message":{"id":"m2",\(u)}}
        {"type":"assistant","timestamp":"2026-12-15T10:00:00.000Z","requestId":"r0","message":{"id":"m0",\(u)}}
        {"type":"user","timestamp":"2026-12-16T02:00:00.000Z","message":{"content":"hi"}}
        """
        var seen = Set<String>()
        #expect(AIQuota.claudeTokens(log, day: day, calendar: cal, seen: &seen) == 2 * 1112)
    }

    /// Codex：用累计数相减，今天最后一次累计减去今天之前最后一次累计
    @Test func codexTodayFromCumulative() {
        func ev(_ ts: String, _ total: Int) -> String {
            #"{"timestamp":"\#(ts)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)}}}}"#
        }
        let log = [ev("2026-12-15T15:00:00.000Z", 500), ev("2026-12-15T16:30:00.000Z", 800), ev("2026-12-16T03:00:00.000Z", 1300), ev("2026-12-16T03:00:01.000Z", 1300)].joined(separator: "\n")
        // 上海时间 12-15 16:30Z = 12-16 00:30，已经算今天；12-15 15:00Z = 23:00 是昨天
        #expect(AIQuota.codexTokens(log, day: day, calendar: cal) == 800)
    }

    /// 大数字的写法：万、亿
    @Test func compactNumbers() {
        #expect(AIQuota.compact(950) == "950")
        #expect(AIQuota.compact(12_300) == "1.2 万")
        #expect(AIQuota.compact(230_000_000) == "2.3 亿")
        #expect(AIQuota.compact(10_000_000) == "1000 万")
        #expect(AIQuota.compact(280_000) == "28 万")
        #expect(AIQuota.compact(200_000_000) == "2 亿")
    }
}

/// 今日 token 增量统计：文件只会往后追加，记住读到哪，下次只读新加的
struct TodayTokenCounterTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    let now = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!

    func claudeLine(_ id: String, _ ts: String = "2026-12-16T01:00:00.000Z") -> String {
        #"{"type":"assistant","timestamp":"\#(ts)","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":9,"cache_creation_input_tokens":0,"cache_read_input_tokens":90}}}"# + "\n"
    }

    @Test func readsOnlyAppendedLines() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-tok-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("a.jsonl")
        try (claudeLine("1") + claudeLine("1")).write(to: f, atomically: true, encoding: .utf8)   // 同一条重复两次

        let counter = TodayTokenCounter()
        #expect(counter.count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]?.tokens == 100)
        #expect(counter.count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]?.tokens == 100)   // 再读不重复算

        let h = try FileHandle(forWritingTo: f)
        try h.seekToEnd()
        try h.write(contentsOf: Data((claudeLine("2") + #"{"type":"assistant","timestamp":"2026-12-16T01:00:0"#).utf8))   // 最后半行还没写完
        try h.close()
        #expect(counter.count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]?.tokens == 200)
        let stats = counter.count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]
        #expect(stats?.messages == 2)
        #expect(stats?.models["claude-opus-5-5"]?.tokens == 200)
        #expect(counter.bytesReadForTesting(f) < Int(try FileManager.default.attributesOfItem(atPath: f.path)[.size] as! UInt64))
    }

    /// 换了一天：从零重新算
    @Test func resetsOnNewDay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-tok-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("a.jsonl")
        try claudeLine("1").write(to: f, atomically: true, encoding: .utf8)
        let counter = TodayTokenCounter()
        #expect(counter.count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]?.tokens == 100)
        let tomorrow = now.addingTimeInterval(86400)
        #expect(counter.count(claude: [f], codex: [], now: tomorrow, calendar: cal)["Claude"]?.tokens == 0)
    }
}

/// Codex 按模型、按条数：每次累计数增加算一条，增加的部分记到当时的模型上
struct CodexModelTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    let now = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!

    @Test func attributesToCurrentModel() throws {
        func ev(_ ts: String, _ total: Int) -> String {
            #"{"timestamp":"\#(ts)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)}}}}"#
        }
        func ctx(_ ts: String, _ model: String) -> String {
            #"{"timestamp":"\#(ts)","type":"turn_context","payload":{"model":"\#(model)"}}"#
        }
        let log = [ev("2026-12-15T15:00:00.000Z", 500), ctx("2026-12-16T01:00:00.000Z", "gpt-a"), ev("2026-12-16T01:00:01.000Z", 800),
                   ev("2026-12-16T01:00:02.000Z", 800), ctx("2026-12-16T02:00:00.000Z", "gpt-b"), ev("2026-12-16T02:00:01.000Z", 1000)].joined(separator: "\n") + "\n"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("s.jsonl")
        try log.write(to: f, atomically: true, encoding: .utf8)
        let s = TodayTokenCounter().count(claude: [], codex: [f], now: now, calendar: cal)["Codex"]
        #expect(s?.tokens == 500)
        #expect(s?.messages == 2)
        #expect(s?.models["gpt-a"]?.tokens == 300)
        #expect(s?.models["gpt-b"]?.tokens == 200)
    }
}

struct AIQuotaDetailTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// 详情：三个数字格（5 小时、本周、今日 Tokens）＋按模型的表格；列表右边是今日用量
    @Test func detailLikeTokensCard() {
        let u = AIQuota.Usage(windows: [.init(kind: .fiveHour, usedPercent: 33, resetsAt: now.addingTimeInterval(1800)),
                                        .init(kind: .weekly, usedPercent: 85, resetsAt: now.addingTimeInterval(86400))], updated: now, plan: "Team 5x")
        var t = AIQuota.TokenStats()
        t.tokens = 240_000_000; t.messages = 640
        t.models = ["claude-opus-5-5": .init(tokens: 230_000_000, messages: 600), "claude-haiku-5-5": .init(tokens: 10_000_000, messages: 40)]
        let out = AIQuota.output(claude: .ok(u), codex: .missing, now: now, tokens: ["Claude": t])
        let it = out.detail!.items[0]
        #expect(it.title == "Claude")
        #expect(it.badge == "Team 5x")
        #expect(it.value == "今 2.4 亿")
        #expect(it.stats?.map(\.title) == ["5 小时", "本周", "今日 Tokens"])
        #expect(it.stats?[2].sub == "640 条消息")
        #expect(it.table?.columns == ["模型", "Tokens", "消息"])
        #expect(it.table?.rows.first == ["claude-opus-5-5", "2.3 亿", "600"])
    }
}

/// 卡片分页：宽卡片一页两家、窄卡片一页一家，多出来的上下滚到下一页；一页只有一家时宽卡片放得下 3 个圆环
struct AIQuotaCardLayoutTests {
    @Test func pages() {
        #expect(AIQuotaCard.pages(count: 1, wide: true) == [[0]])
        #expect(AIQuotaCard.pages(count: 2, wide: true) == [[0, 1]])
        #expect(AIQuotaCard.pages(count: 3, wide: true) == [[0, 1], [2]])
        #expect(AIQuotaCard.pages(count: 2, wide: false) == [[0], [1]])
        #expect(AIQuotaCard.pages(count: 0, wide: true) == [])
        // 窄但高的卡片：上下叠两家
        #expect(AIQuotaCard.pages(count: 3, wide: false, tall: true) == [[0, 1], [2]])
    }

    /// 窄卡片右上角去掉「今」，免得被截断
    @Test func narrowTrailing() {
        #expect(AIQuotaCard.trailing("今 7.5 亿 · $331", wide: false) == "7.5 亿 · $331")
        #expect(AIQuotaCard.trailing("今 7.5 亿 · $331", wide: true) == "今 7.5 亿 · $331")
        #expect(AIQuotaCard.trailing("今 7.5 亿", wide: false) == "今 7.5 亿")
        #expect(AIQuotaCard.trailing(nil, wide: false) == "")
    }

    @Test func ringsPerColumn() {
        #expect(AIQuotaCard.maxRings(columns: 1, wide: true) == 3)
        #expect(AIQuotaCard.maxRings(columns: 2, wide: true) == 2)
        #expect(AIQuotaCard.maxRings(columns: 1, wide: false) == 2)
    }
}

/// Claude 额度临时读不到（网络断一下、接口限流）时，先用 30 分钟内上次读到的；登录过期照样提示
struct ClaudeFallbackTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func usage(_ ago: TimeInterval) -> AIQuota.Usage {
        AIQuota.Usage(windows: [.init(kind: .fiveHour, usedPercent: 40, resetsAt: nil)], updated: now.addingTimeInterval(-ago))
    }

    @Test func usesRecentLastValue() {
        #expect(AIQuota.claudeFallback(.failed("x"), transient: true, last: usage(10 * 60), now: now) == .ok(usage(10 * 60)))
    }

    @Test func tooOldShowsError() {
        #expect(AIQuota.claudeFallback(.failed("x"), transient: true, last: usage(40 * 60), now: now) == .failed("x"))
        #expect(AIQuota.claudeFallback(.failed("x"), transient: true, last: nil, now: now) == .failed("x"))
    }

    @Test func loginProblemsAreNotHidden() {
        #expect(AIQuota.claudeFallback(.failed("expired"), transient: false, last: usage(60), now: now) == .failed("expired"))
    }

    @Test func successPassesThrough() {
        #expect(AIQuota.claudeFallback(.ok(usage(0)), transient: false, last: usage(60), now: now) == .ok(usage(0)))
    }
}

/// 近 7 天的用量：今天的照旧单独算，7 天前的不算
struct WeekTokenTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    let now = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!   // 上海 12-16 12:00

    func claudeLine(_ id: String, _ ts: String) -> String {
        #"{"type":"assistant","timestamp":"\#(ts)","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":9,"cache_creation_input_tokens":0,"cache_read_input_tokens":90}}}"# + "\n"
    }

    @Test func claudeWeek() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-week-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("a.jsonl")
        // 今天、3 天前、6 天前（12-10，还在 7 天里）、7 天前（12-09，不算）；今天那条重复一次
        let log = claudeLine("1", "2026-12-16T01:00:00.000Z") + claudeLine("1", "2026-12-16T01:00:00.000Z")
            + claudeLine("2", "2026-12-13T01:00:00.000Z") + claudeLine("3", "2026-12-09T17:00:00.000Z")
            + claudeLine("4", "2026-12-09T15:00:00.000Z")
        try log.write(to: f, atomically: true, encoding: .utf8)
        let s = try #require(TodayTokenCounter().count(claude: [f], codex: [], now: now, calendar: cal)["Claude"])
        #expect(s.tokens == 100)
        #expect(s.messages == 1)
        #expect(s.week == 300)
    }

    @Test func codexWeek() throws {
        func ev(_ ts: String, _ total: Int) -> String {
            #"{"timestamp":"\#(ts)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)}}}}"#
        }
        // 12-09 15:00Z（上海 23:00，7 天前）只定起点；12-12 加 300；今天加 200
        let log = [ev("2026-12-09T15:00:00.000Z", 500), ev("2026-12-12T01:00:00.000Z", 800), ev("2026-12-16T01:00:00.000Z", 1000)].joined(separator: "\n") + "\n"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-week-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("s.jsonl")
        try log.write(to: f, atomically: true, encoding: .utf8)
        let s = try #require(TodayTokenCounter().count(claude: [], codex: [f], now: now, calendar: cal)["Codex"])
        #expect(s.tokens == 200)
        #expect(s.week == 500)
    }
}

/// tokscale 周榜：读一页、算名次、离下一档还差多少
struct TokscaleBoardTests {
    @Test func parsesPage() throws {
        let json = #"{"users":[{"rank":1,"username":"a","totalTokens":900},{"rank":2,"username":"b","totalTokens":500}],"pagination":{"page":1,"limit":100,"totalUsers":755,"hasNext":true}}"#
        let p = try #require(TokscaleBoard.page(Data(json.utf8)))
        #expect(p.tokens == [900, 500])
        #expect(p.total == 755)
        #expect(p.hasNext)
        #expect(TokscaleBoard.page(Data("oops".utf8)) == nil)
    }

    /// 点卡片上的名次打开网页上的周榜（和这里算名次用的是同一个榜）
    @Test func leaderboardLink() {
        #expect(TokscaleBoard.leaderboardURL.absoluteString == "https://tokscale.ai/leaderboard?period=week")
    }

    /// 读到的还都比我多、后面还有：不知道名次；读到比我少的就能算
    @Test func placeNeedsEnoughEntries() {
        let at = Date(timeIntervalSince1970: 0)
        let top = (1...300).map { 1000 - $0 }   // 999 … 700
        let partial = TokscaleBoard(tokens: Array(top.prefix(100)), total: 755, complete: false, fetched: at)
        #expect(partial.place(750) == nil)
        let more = TokscaleBoard(tokens: top, total: 755, complete: false, fetched: at)
        let p = more.place(748)   // 比我多的是 999…749 这 251 个（并列的 748 不算）：第 252 名
        #expect(p == TokscaleBoard.Place(rank: 252, total: 755, percent: 34, nextRank: 200, gap: 1000 - 200 - 748 + 1))
        // 名次进了前 10：没有下一档
        #expect(more.place(995)?.nextRank == nil)
        #expect(more.place(995)?.rank == 5)
        // 整个榜都读完了，比谁都少：最后一名之后
        let all = TokscaleBoard(tokens: [30, 20], total: 2, complete: true, fetched: at)
        #expect(all.place(10)?.rank == 3)
    }
}

/// 详情里的「近 7 天」：总量、周榜名次、进下一档还差多少
struct AIQuotaWeekDetailTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func stats(_ today: Int, week: Int) -> AIQuota.TokenStats {
        var t = AIQuota.TokenStats(); t.tokens = today; t.messages = 10; t.week = week; return t
    }

    @Test func weekItemWithRank() throws {
        let board = TokscaleBoard(tokens: (1...300).map { 6_000_000_000 - $0 * 10_000_000 }, total: 755, complete: false, fetched: now)
        let out = AIQuota.output(claude: .missing, codex: .missing, now: now,
                                 tokens: ["Claude": stats(220_000_000, week: 3_900_000_000), "Codex": stats(0, week: 2_800_000)],
                                 board: board)
        let it = try #require(out.detail?.items.last)
        #expect(it.title == "近 7 天")
        #expect(it.value == "39 亿")
        #expect(it.stats?.map(\.title) == ["近 7 天", "tokscale 周榜", "进前 200 名还差"])
        #expect(it.stats?[0].sub == "Claude + Codex")
        #expect(it.stats?[1].value == "第 210 名")
        #expect(it.stats?[1].sub == "755 人中前 28%")
        #expect(it.stats?[2].value == "9720 万")
        // 卡片标题旁的小标签
        #expect(out.badge == "周榜第 210")
        // 存进缓存再读出来还在
        let back = try JSONDecoder().decode(PluginOutput.self, from: JSONEncoder().encode(out))
        #expect(back.badge == "周榜第 210")
        // 窄卡片放不下，不显示
        #expect(AIQuotaCard.badge(out.badge, wide: true) == "周榜第 210")
        #expect(AIQuotaCard.badge(out.badge, wide: false) == nil)
    }

    /// 榜单读不到：照样显示用量，名次那格说读不到
    @Test func weekItemWithoutBoard() throws {
        let out = AIQuota.output(claude: .missing, codex: .missing, now: now, tokens: ["Claude": stats(1, week: 50_000_000)], board: nil)
        let it = try #require(out.detail?.items.last)
        #expect(it.stats?.map(\.title) == ["近 7 天", "tokscale 周榜"])
        #expect(it.stats?[1].value == "暂时读不到")
        #expect(out.badge == nil)
    }

    /// 没有用量：不加这一项
    @Test func noWeekItemWithoutTokens() {
        let out = AIQuota.output(claude: .missing, codex: .missing, now: now, tokens: [:])
        #expect(out.detail == nil)
    }
}

/// 按天存下的统计：重启后接着上次读到的地方读，不用把 7 天的记录重读一遍
struct TokenLedgerTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    let now = ISO8601DateFormatter().date(from: "2026-12-16T04:00:00Z")!

    func line(_ id: String, _ ts: String, input: Int = 1) -> String {
        #"{"type":"assistant","timestamp":"\#(ts)","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":\#(input),"output_tokens":9,"cache_creation_input_tokens":0,"cache_read_input_tokens":90}}}"# + "\n"
    }

    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-ledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 重启后（新的计数器、同一个存档）只读新加的：前面的行就算被改了也不会再读
    @Test func resumesFromSavedOffset() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("ledger.json")
        let f = dir.appendingPathComponent("a.jsonl")
        try (line("1", "2026-12-13T01:00:00.000Z") + line("2", "2026-12-16T01:00:00.000Z")).write(to: f, atomically: true, encoding: .utf8)
        let a = TodayTokenCounter(store: store).count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]
        #expect(a?.tokens == 100 && a?.week == 200)

        // 把已经读过的第一行原地改掉（长度不变），再追加一条今天的
        var text = try String(contentsOf: f, encoding: .utf8)
        text = text.replacingOccurrences(of: #""input_tokens":1,"output_tokens":9,"cache_creation_input_tokens":0,"cache_read_input_tokens":90}}}"# + "\n" + #"{"type":"assistant","timestamp":"2026-12-16"#,
                                         with: #""input_tokens":9,"output_tokens":9,"cache_creation_input_tokens":0,"cache_read_input_tokens":90}}}"# + "\n" + #"{"type":"assistant","timestamp":"2026-12-16"#)
        try (text + line("3", "2026-12-16T02:00:00.000Z")).write(to: f, atomically: true, encoding: .utf8)
        let b = TodayTokenCounter(store: store).count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]
        #expect(b?.tokens == 200)
        #expect(b?.week == 300)
        #expect(b?.messages == 2)
        #expect(b?.models["claude-opus-5-5"]?.tokens == 200)
    }

    /// 过了 7 天的不算，也不再存
    @Test func dropsOldDays() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("ledger.json")
        let f = dir.appendingPathComponent("a.jsonl")
        try line("1", "2026-12-16T01:00:00.000Z").write(to: f, atomically: true, encoding: .utf8)
        let counter = TodayTokenCounter(store: store)
        #expect(counter.count(claude: [f], codex: [], now: now, calendar: cal)["Claude"]?.week == 100)
        let later = now.addingTimeInterval(8 * 86400)
        let s = TodayTokenCounter(store: store).count(claude: [], codex: [], now: later, calendar: cal)["Claude"]
        #expect(s?.week == 0 && s?.tokens == 0)
    }

    /// 同一条回复被复制到另一个记录文件（比如续接的会话）：重启后也只算一次
    @Test func dedupesAcrossRestarts() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("ledger.json")
        let f1 = dir.appendingPathComponent("a.jsonl"), f2 = dir.appendingPathComponent("b.jsonl")
        try line("1", "2026-12-16T01:00:00.000Z").write(to: f1, atomically: true, encoding: .utf8)
        _ = TodayTokenCounter(store: store).count(claude: [f1], codex: [], now: now, calendar: cal)
        try (line("1", "2026-12-16T01:00:00.000Z") + line("2", "2026-12-16T03:00:00.000Z")).write(to: f2, atomically: true, encoding: .utf8)
        let s = TodayTokenCounter(store: store).count(claude: [f1, f2], codex: [], now: now, calendar: cal)["Claude"]
        #expect(s?.tokens == 200)
        #expect(s?.messages == 2)
    }

    /// Codex：重启后接着用上次的累计数算增量
    @Test func codexResumes() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("ledger.json")
        let f = dir.appendingPathComponent("s.jsonl")
        func ev(_ ts: String, _ total: Int) -> String {
            #"{"timestamp":"\#(ts)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)}}}}"# + "\n"
        }
        try (ev("2026-12-16T01:00:00.000Z", 500)).write(to: f, atomically: true, encoding: .utf8)
        #expect(TodayTokenCounter(store: store).count(claude: [], codex: [f], now: now, calendar: cal)["Codex"]?.tokens == 500)
        try (ev("2026-12-16T01:00:00.000Z", 500) + ev("2026-12-16T02:00:00.000Z", 800)).write(to: f, atomically: true, encoding: .utf8)
        let s = TodayTokenCounter(store: store).count(claude: [], codex: [f], now: now, calendar: cal)["Codex"]
        #expect(s?.tokens == 800)
        #expect(s?.week == 800)
    }
}

/// 每小时在后台读一次新增的用量记录：记录被删之前先记下来
struct TokenUsageScheduleTests {
    @Test func hourlyLowPriority() {
        let s = TokenUsageSchedule.makeScheduler()
        #expect(s.interval == 3600)
        #expect(s.tolerance == 600)
        #expect(s.repeats)
        #expect(s.qualityOfService == .utility)
        #expect(s.identifier == "com.jack.knot.token-usage")
    }
}

/// Codex 额度：拿本机 Codex 的登录直接查；查不到才用上次的或会话记录里的，并标明是几点的数据
struct CodexLiveQuotaTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let reply = #"{"email":"a@example.com","plan_type":"plus","rate_limit":{"allowed":true,"limit_reached":false,"primary_window":{"used_percent":13,"limit_window_seconds":18000,"reset_after_seconds":17243,"reset_at":1800010000},"secondary_window":{"used_percent":2,"limit_window_seconds":604800,"reset_after_seconds":604043,"reset_at":1800500000}},"additional_rate_limits":null}"#
    static let auth = #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"access_token":"at-1","refresh_token":"rt-1","account_id":"acc-1"}}"#

    /// 记下发出去的请求，按给定的结果回
    final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [URLRequest] = []
        let result: Result<(Data, Int), URLError>
        init(_ code: Int, _ body: String = "{}") { result = .success((Data(body.utf8), code)) }
        init(error: URLError) { result = .failure(error) }
        var requests: [URLRequest] { lock.withLock { seen } }
        @Sendable func send(_ r: URLRequest) async throws -> (Data, Int) {
            lock.withLock { seen.append(r) }
            return try result.get()
        }
    }

    /// 假的 ~/.codex：auth 是登录文件，logged 是会话记录里那条额度的时间（本周用到 100%，还有两天才重置）
    func home(auth: String? = CodexLiveQuotaTests.auth, logged: Date?) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let auth { try Data(auth.utf8).write(to: dir.appendingPathComponent("auth.json")) }
        if let logged {
            let day = dir.appendingPathComponent("sessions/" + AIQuota.codexDayPath(logged))
            try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
            let ts = ISO8601DateFormatter.withFraction.string(from: logged)
            let line = #"{"timestamp":"\#(ts)","payload":{"rate_limits":{"primary":{"used_percent":2,"window_minutes":300,"resets_at":\#(Int(logged.timeIntervalSince1970) + 18000)},"secondary":{"used_percent":100,"window_minutes":10080,"resets_at":\#(Int(now.timeIntervalSince1970) + 172_800)},"plan_type":"plus"}}}"#
            try Data(line.utf8).write(to: day.appendingPathComponent("rollout-1.jsonl"))
        }
        return dir
    }

    func usage(_ s: AIQuota.Status) -> AIQuota.Usage? { if case .ok(let u) = s { u } else { nil } }

    @Test func parsesReply() throws {
        let u = try #require(AIQuota.parseCodexUsage(Data(Self.reply.utf8), now: now))
        #expect(u.windows == [.init(kind: .fiveHour, usedPercent: 13, resetsAt: Date(timeIntervalSince1970: 1_800_010_000)),
                              .init(kind: .weekly, usedPercent: 2, resetsAt: Date(timeIntervalSince1970: 1_800_500_000))])
        #expect(u.plan == "Plus")
        #expect(u.updated == now)
        #expect(u.live)
        #expect(AIQuota.parseCodexUsage(Data(#"{"plan_type":"plus","rate_limit":null}"#.utf8), now: now) == nil)
        #expect(AIQuota.parseCodexUsage(Data("<html>".utf8), now: now) == nil)
    }

    /// 只有一个每周窗口时它排在第一个：看时长，不能当成 5 小时
    @Test func windowKindFollowsLength() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":40,"limit_window_seconds":604800,"reset_at":1800500000},"secondary_window":null}}"#
        #expect(try #require(AIQuota.parseCodexUsage(Data(json.utf8), now: now)).windows.map(\.kind) == [.weekly])
    }

    @Test func readsCredential() {
        #expect(AIQuota.codexCredential(Data(Self.auth.utf8)) == .init(token: "at-1", account: "acc-1"))
        // 用 API key 登录的没有订阅额度
        #expect(AIQuota.codexCredential(Data(#"{"auth_mode":"apikey","OPENAI_API_KEY":"k","tokens":null}"#.utf8)) == nil)
        #expect(AIQuota.codexCredential(Data("x".utf8)) == nil)
    }

    /// 额度提前重置了：会话记录还停在昨天的 100%，要显示刚查到的
    @Test func liveBeatsOldLog() async throws {
        let dir = try home(logged: now.addingTimeInterval(-64_000))
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = Server(200, Self.reply)
        let u = try #require(usage(await AIQuota.loadCodex(now: now, home: dir, send: server.send)))
        #expect(u.window(.weekly)?.usedPercent == 2)
        #expect(u.live)
        let r = try #require(server.requests.first)
        #expect(r.url?.absoluteString == "https://chatgpt.com/backend-api/wham/usage")
        #expect(r.httpMethod == "GET")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer at-1")
        #expect(r.value(forHTTPHeaderField: "ChatGPT-Account-Id") == "acc-1")
    }

    /// 断网：用会话记录里的，并标成不是刚查到的
    @Test func offlineUsesLog() async throws {
        let at = now.addingTimeInterval(-64_000)
        let dir = try home(logged: at)
        defer { try? FileManager.default.removeItem(at: dir) }
        let u = try #require(usage(await AIQuota.loadCodex(now: now, home: dir, send: Server(error: URLError(.timedOut)).send)))
        #expect(u.window(.weekly)?.usedPercent == 100)
        #expect(u.live == false)
        #expect(u.updated == at)
    }

    /// 上次查到的和会话记录里的，哪个新用哪个
    @Test func fallbackPicksNewer() async throws {
        let last = LastValue<AIQuota.Usage>()
        let dir = try home(logged: now.addingTimeInterval(-64_000))
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = await AIQuota.loadCodex(now: now.addingTimeInterval(-300), home: dir, last: last, send: Server(200, Self.reply).send)
        let u = try #require(usage(await AIQuota.loadCodex(now: now, home: dir, last: last, send: Server(503).send)))
        #expect(u.window(.weekly)?.usedPercent == 2)
        #expect(u.live == false)
        #expect(u.updated == now.addingTimeInterval(-300))

        let fresh = try home(logged: now.addingTimeInterval(-60))
        defer { try? FileManager.default.removeItem(at: fresh) }
        let v = try #require(usage(await AIQuota.loadCodex(now: now, home: fresh, last: last, send: Server(503).send)))
        #expect(v.window(.weekly)?.usedPercent == 100)
    }

    /// 登录被拒：只问一次，不去刷新、不改登录文件（会把 Codex 弄掉线）
    @Test func rejectedLoginIsLeftAlone() async throws {
        let dir = try home(logged: nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = Server(401)
        #expect(await AIQuota.loadCodex(now: now, home: dir, send: server.send) == .failed("Codex 登录过期，打开 Codex 用一下就好"))
        #expect(server.requests.count == 1)
        #expect(try String(contentsOf: dir.appendingPathComponent("auth.json"), encoding: .utf8) == Self.auth)
        #expect(await AIQuota.loadCodex(now: now, home: dir, send: Server(500).send) == .failed("Codex 额度暂时读不到"))
    }

    /// 没有订阅登录就不联网，只看会话记录；什么都没有算没装
    @Test func withoutLoginStaysLocal() async throws {
        let server = Server(200, Self.reply)
        let dir = try home(auth: nil, logged: now.addingTimeInterval(-60))
        let empty = try home(auth: nil, logged: nil)
        defer { for d in [dir, empty] { try? FileManager.default.removeItem(at: d) } }
        #expect(usage(await AIQuota.loadCodex(now: now, home: dir, send: server.send))?.live == false)
        #expect(await AIQuota.loadCodex(now: now, home: empty, send: server.send) == .missing)
        #expect(server.requests.isEmpty)
    }

    /// 卡片上：刚查到的不标；不是刚查到、又超过 10 分钟的，套餐旁边写明是几点的
    @Test func oldDataIsLabelled() {
        func out(_ ago: TimeInterval, live: Bool) -> PluginOutput {
            var u = AIQuota.Usage(windows: [.init(kind: .weekly, usedPercent: 100, resetsAt: now.addingTimeInterval(86400))],
                                  updated: now.addingTimeInterval(-ago), plan: "Plus")
            u.live = live
            return AIQuota.output(claude: .missing, codex: .ok(u), now: now)
        }
        let old = out(86400, live: false)
        #expect(old.pages[0].value == "Plus")
        #expect(old.pages[0].note?.hasSuffix(" 的数据") == true)
        #expect(old.detail?.items[0].note?.contains("没查到最新的 Codex 额度") == true)
        #expect(out(120, live: false).pages[0].note == nil)
        #expect(out(0, live: true).pages[0].note == nil)
        #expect(out(0, live: true).detail?.items[0].note?.contains("没查到") == false)
    }
}
