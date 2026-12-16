import Testing
import Foundation
@testable import Knot

/// AI 额度小组件：Claude Code 和 Codex 的 5 小时、每周额度还剩多少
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

    /// 每家一行：大字是 5 小时额度剩余，小字是每周剩余和 5 小时额度多久后重置；进度条是 5 小时剩余
    @Test func oneRowPerProvider() {
        let out = AIQuota.output(claude: .ok(q([31, 51], resetIn: [3600, 86400 * 2])), codex: .ok(q([11, 2], resetIn: [7200, 86400 * 6])), now: now)
        let rows = out.pages[0].rows ?? []
        #expect(rows.map(\.label) == ["Claude", "Codex"])
        #expect(rows[0].value == "剩 69%")
        #expect(rows[0].progress == 0.69)
        #expect(rows[0].detail == "每周剩 49% · 1 小时 0 分后重置")
        #expect(rows[1].value == "剩 89%")
        #expect(rows[1].tint == nil)
        // 详情里两个额度分开列
        #expect(out.detail?.items.map(\.title) == ["Claude", "Codex"])
        #expect(out.detail?.items[0].stats?.map(\.title) == ["5 小时", "每周"])
    }

    /// 快用完了变色（看两个额度里剩得少的）：不到 20% 橙色，不到 5% 红色
    @Test func tintsWhenLow() {
        #expect(AIQuota.output(claude: .ok(q([10, 85], resetIn: [600, 600])), codex: .missing, now: now).pages[0].rows?[0].tint == "orange")
        #expect(AIQuota.output(claude: .ok(q([97, 10], resetIn: [600, 600])), codex: .missing, now: now).pages[0].rows?[0].tint == "red")
    }

    /// 没装的那家不显示；出错的显示原因
    @Test func missingAndErrors() {
        let out = AIQuota.output(claude: .failed("Claude Code 登录过期，打开 Claude Code 用一下就好"), codex: .missing, now: now)
        let rows = out.pages[0].rows ?? []
        #expect(rows.count == 1)
        #expect(rows[0].label == "Claude")
        #expect(rows[0].detail?.contains("登录过期") == true)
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
