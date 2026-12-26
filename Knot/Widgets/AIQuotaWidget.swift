import Foundation

/// 内置小组件「AI 额度」：Claude Code 和 Codex 订阅的 5 小时、每周额度用了多少（和 claude.ai 一样显示已用）。
/// 两家都用本机已有的登录去问官方的用量接口（接口没公开文档，变了要跟着改）：
/// Claude 用 Claude Code 存在钥匙串里的，Codex 用 ~/.codex/auth.json 里的。
/// Codex 查不到时用上次查到的或会话记录里的 rate_limits（用过 codex 才会有新的，额度提前重置时会是旧数）。
/// 只读，不刷新、不改写任何登录凭证。
enum AIQuota {
    enum Kind: Equatable, Sendable { case fiveHour, weekly }

    struct Window: Equatable, Sendable {
        var kind: Kind
        var usedPercent: Double
        var resetsAt: Date?
        /// 只算某个模型的额度（如 Fable）；nil 是全部模型
        var scope: String? = nil

        /// 已用百分比；过了重置时间的（Codex 的记录可能是昨天的）按 0 算
        func used(at now: Date) -> Double {
            if let r = resetsAt, r <= now { return 0 }
            return max(0, min(100, usedPercent))
        }
    }

    struct Usage: Equatable, Sendable {
        var windows: [Window]
        var updated: Date?
        /// 套餐名，如 Team 5x、Plus
        var plan: String?
        /// 用到多少变橙、变红；Claude 接口的 meter 会给，没有就用 75 / 90
        var warning: Double = 75
        var critical: Double = 90
        /// 刚从接口查到的；false 是没查到、拿上次的或会话记录里的顶上
        var live = true
        func window(_ k: Kind) -> Window? { windows.first { $0.kind == k } }
    }

    enum Status: Equatable, Sendable {
        case ok(Usage)
        /// 没装这个工具：不显示
        case missing
        case failed(String)
    }

    /// 今天用了多少：总 token、消息条数、按模型分；cost 是按官方 API 标价估算的美元，unpriced 是没有价格、没算进去的条数。
    /// week 是近 7 天（含今天）的总 token
    struct TokenStats: Equatable, Sendable, Codable {
        struct Model: Equatable, Sendable, Codable { var tokens = 0; var messages = 0; var cost = 0.0 }
        var tokens = 0
        var week = 0
        var messages = 0
        var cost = 0.0
        var unpriced = 0
        var models: [String: Model] = [:]
        mutating func add(_ n: Int, model: String?, cost c: Double? = nil) {
            tokens += n; messages += 1
            if let c { cost += c } else { unpriced += 1 }
            let m = (model?.isEmpty == false) ? model! : "?"
            models[m, default: Model()].tokens += n
            models[m, default: Model()].messages += 1
            models[m, default: Model()].cost += c ?? 0
        }
        static func + (a: TokenStats, b: TokenStats) -> TokenStats {
            var r = a
            r.tokens += b.tokens; r.week += b.week; r.messages += b.messages; r.cost += b.cost; r.unpriced += b.unpriced
            for (k, v) in b.models {
                r.models[k, default: Model()].tokens += v.tokens
                r.models[k, default: Model()].messages += v.messages
                r.models[k, default: Model()].cost += v.cost
            }
            return r
        }
    }

    struct CodexCredential: Equatable { var token: String; var account: String? }

    struct Credential: Equatable { var token: String; var expires: Date?; var subscription: String?; var tier: String? }

    // MARK: 解析

    /// Codex 会话记录（一行一个 JSON）里最后一条带 rate_limits 的
    static func parseCodex(_ text: String) -> Usage? {
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  let rl = payload["rate_limits"] as? [String: Any] else { continue }
            var windows: [Window] = []
            for (key, kind) in [("primary", Kind.fiveHour), ("secondary", Kind.weekly)] {
                guard let w = rl[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { continue }
                let reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                windows.append(Window(kind: kind, usedPercent: used, resetsAt: reset))
            }
            guard !windows.isEmpty else { continue }
            return Usage(windows: windows, updated: (obj["timestamp"] as? String).flatMap(parseDate), plan: codexPlan(rl["plan_type"]), live: false)
        }
        return nil
    }

    /// ~/.codex/auth.json 里的 ChatGPT 登录；用 API key 的没有订阅额度，返回 nil
    static func codexCredential(_ data: Data) -> CodexCredential? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t = obj["tokens"] as? [String: Any], let token = t["access_token"] as? String, !token.isEmpty else { return nil }
        return CodexCredential(token: token, account: t["account_id"] as? String)
    }

    /// OpenAI 的用量接口。窗口是 5 小时还是每周看时长：只有每周额度时它排在 primary
    static func parseCodexUsage(_ data: Data, now: Date) -> Usage? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rl = obj["rate_limit"] as? [String: Any] else { return nil }
        let windows = [("primary_window", Kind.fiveHour), ("secondary_window", Kind.weekly)].compactMap { key, usual -> Window? in
            guard let w = rl[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { return nil }
            let kind: Kind = switch (w["limit_window_seconds"] as? NSNumber)?.intValue {
            case 18_000: .fiveHour
            case 604_800: .weekly
            default: usual
            }
            return Window(kind: kind, usedPercent: used, resetsAt: (w["reset_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
        }
        return windows.isEmpty ? nil : Usage(windows: windows, updated: now, plan: codexPlan(obj["plan_type"]))
    }

    /// plus → Plus
    private static func codexPlan(_ v: Any?) -> String? { (v as? String).map { $0.prefix(1).uppercased() + $0.dropFirst() } }

    /// Anthropic 用量接口：优先读 limits 列表（session、weekly_all、按模型的 weekly_scoped），没有就读 five_hour / seven_day
    static func parseClaude(_ data: Data, now: Date) -> Usage? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var windows: [Window] = []
        for l in obj["limits"] as? [[String: Any]] ?? [] {
            let kind: Kind
            var scope: String?
            switch l["kind"] as? String {
            case "session": kind = .fiveHour
            case "weekly_all": kind = .weekly
            case "weekly_scoped":
                kind = .weekly
                scope = ((l["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
                guard scope != nil else { continue }
            default: continue   // 不认识的新种类先不显示
            }
            guard let used = ((l["percent_precise"] ?? l["percent"]) as? NSNumber)?.doubleValue else { continue }
            windows.append(Window(kind: kind, usedPercent: used, resetsAt: (l["resets_at"] as? String).flatMap(parseDate), scope: scope))
        }
        if windows.isEmpty {
            for (key, kind) in [("five_hour", Kind.fiveHour), ("seven_day", Kind.weekly)] {
                guard let w = obj[key] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue else { continue }
                windows.append(Window(kind: kind, usedPercent: used, resetsAt: (w["resets_at"] as? String).flatMap(parseDate)))
            }
        }
        guard !windows.isEmpty else { return nil }
        var u = Usage(windows: windows, updated: now)
        if let m = obj["meter"] as? [String: Any] {
            if let w = (m["warning"] as? NSNumber)?.doubleValue { u.warning = w }
            if let c = (m["critical"] as? NSNumber)?.doubleValue { u.critical = c }
        }
        return u
    }

    /// Claude Code 钥匙串条目里的 JSON
    static func claudeCredential(_ raw: String) -> Credential? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let o = obj["claudeAiOauth"] as? [String: Any], let token = o["accessToken"] as? String, !token.isEmpty else { return nil }
        let exp = (o["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return Credential(token: token, expires: exp, subscription: o["subscriptionType"] as? String, tier: o["rateLimitTier"] as? String)
    }

    /// team + default_claude_max_5x → Team 5x
    static func claudePlan(subscription: String?, tier: String?) -> String? {
        guard let s = subscription, !s.isEmpty else { return nil }
        var name = s.prefix(1).uppercased() + s.dropFirst()
        if let t = tier, let m = t.range(of: #"\d+x$"#, options: .regularExpression) { name += " " + t[m] }
        return name
    }

    // MARK: 今天的 token

    /// Claude Code 对话记录：今天的回复把输入、输出、缓存都加上；同一条回复（消息 id＋请求 id）只算一次
    static func claudeTokens(_ text: String, day: Date, calendar: Calendar = .current, seen: inout Set<String>) -> Int {
        text.split(separator: "\n").reduce(0) { $0 + (claudeLine($1, day: day, calendar: calendar, seen: &seen)?.tokens ?? 0) }
    }

    /// 整行解析太慢（回复里带着完整对话内容）：只抓时间戳、两个 id 和 usage 那一小段
    static func claudeLine(_ line: Substring, day: Date, calendar: Calendar, seen: inout Set<String>) -> (tokens: Int, model: String?, cost: Double?)? {
        claudeEntry(line, accept: { calendar.isDate($0, inSameDayAs: day) }, seen: &seen).map { ($0.tokens, $0.model, $0.cost) }
    }

    /// 同上，但带回这条回复的时间；accept 决定哪些时间要算
    static func claudeEntry(_ line: Substring, accept: (Date) -> Bool, seen: inout Set<String>) -> (date: Date, tokens: Int, model: String?, cost: Double?)? {
        guard let e = Array(line.utf8).withUnsafeBytes({ claudeParse($0, accept: accept) }) else { return nil }
        if let key = e.key { guard seen.insert(key).inserted else { return nil } }
        return (e.date, e.tokens, e.model, e.cost)
    }

    /// 解析一条回复，不去重；key 是「消息 id|请求 id」，两个都没有时是 nil
    static func claudeParse(_ line: UnsafeRawBufferPointer, accept: (Date) -> Bool) -> (date: Date, key: String?, tokens: Int, model: String?, cost: Double?)? {
        guard line.offset(of: "\"type\":\"assistant\"") != nil,
              let date = line.field("\"timestamp\":\"").flatMap(parseDate), accept(date),
              let usage = line.object("\"usage\":"),
              let u = try? JSONSerialization.jsonObject(with: usage) as? [String: Any] else { return nil }
        let key = "\(line.field("\"id\":\"msg_") ?? "")|\(line.field("\"requestId\":\"") ?? "")"
        func int(_ d: [String: Any]?, _ k: String) -> Int { (d?[k] as? NSNumber)?.intValue ?? 0 }
        let write = int(u, "cache_creation_input_tokens")
        // 写缓存分 5 分钟和 1 小时两档，价格不同；没有分档的按 5 分钟
        let write1h = min(write, int(u["cache_creation"] as? [String: Any], "ephemeral_1h_input_tokens"))
        let used = TokenPricing.Usage(input: int(u, "input_tokens"), output: int(u, "output_tokens"),
                                      write5m: write - write1h, write1h: write1h, read: int(u, "cache_read_input_tokens"))
        let model = line.field("\"model\":\"")
        return (date, key == "|" ? nil : key, used.prompt + used.output, model, model.flatMap { TokenPricing.cost(used, model: $0) })
    }

    /// Codex 会话记录：累计用量，今天最后一次减去今天之前最后一次
    static func codexTokens(_ text: String, day: Date, calendar: Calendar = .current) -> Int {
        var acc = CodexAcc()
        for line in text.split(separator: "\n") { codexLine(line, day: day, calendar: calendar, into: &acc) }
        return acc.today
    }

    /// Codex 一个会话文件读到哪：上次的累计数（总数和各项）、当前模型、今天的统计
    struct CodexAcc {
        var last = 0
        /// 累计的输入（含缓存）、读缓存、写缓存、输出
        var parts = [0, 0, 0, 0]
        var model: String?
        var stats = TokenStats()
        /// 近 7 天的总数
        var week = 0
        var today: Int { stats.tokens }
    }

    /// 累计数每增加一次算一条，增加的部分记到当时的模型上；今天之前的只用来定起点
    static func codexLine(_ line: Substring, day: Date, calendar: Calendar, weekFrom: Date? = nil, into acc: inout CodexAcc) {
        guard let d = Array(line.utf8).withUnsafeBytes({ codexDelta($0, into: &acc) }) else { return }
        if calendar.isDate(d.date, inSameDayAs: day) { acc.stats.add(d.tokens, model: d.model, cost: d.cost) }
        if let w = weekFrom, d.date >= w { acc.week += d.tokens }
    }

    /// 读一行：换模型就记下；累计数增加了就返回这次增加的量（什么时候、多少、哪个模型、多少钱），并更新累计数
    static func codexDelta(_ line: UnsafeRawBufferPointer, into acc: inout CodexAcc) -> (date: Date, tokens: Int, model: String?, cost: Double?)? {
        if line.offset(of: "\"turn_context\"") != nil, let m = line.field("\"model\":\"") { acc.model = m; return nil }
        guard line.offset(of: "\"total_token_usage\"") != nil, let base = line.baseAddress,
              let obj = try? JSONSerialization.jsonObject(with: Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base), count: line.count, deallocator: .none)) as? [String: Any],
              let ts = (obj["timestamp"] as? String).flatMap(parseDate),
              let info = (obj["payload"] as? [String: Any])?["info"] as? [String: Any],
              let usage = info["total_token_usage"] as? [String: Any],
              let total = (usage["total_tokens"] as? NSNumber)?.intValue else { return nil }
        let parts = ["input_tokens", "cached_input_tokens", "cache_write_input_tokens", "output_tokens"]
            .map { (usage[$0] as? NSNumber)?.intValue ?? 0 }
        defer {
            acc.last = max(acc.last, total)
            acc.parts = zip(parts, acc.parts).map { max($0, $1) }
        }
        guard total > acc.last else { return nil }
        let d = zip(parts, acc.parts).map { max(0, $0 - $1) }
        // OpenAI 的 input 含读写缓存，扣出来才是没走缓存的部分
        let u = TokenPricing.Usage(input: max(0, d[0] - d[1] - d[2]), output: d[3], write5m: d[2], read: d[1])
        return (ts, total - acc.last, acc.model, acc.model.flatMap { TokenPricing.cost(u, model: $0) })
    }

    /// 1.2 万、2.3 亿
    static func compact(_ n: Int, chinese: Bool = Formatters.usesChinese) -> String {
        guard chinese else { return Formatters.western(n) }
        func one(_ d: Double, _ unit: String) -> String {
            var s = d >= 100 ? String(format: "%.0f", d) : String(format: "%.1f", d)
            if s.hasSuffix(".0") { s.removeLast(2) }
            return s + " " + unit
        }
        if n >= 100_000_000 { return one(Double(n) / 100_000_000, "亿") }
        if n >= 10_000 { return one(Double(n) / 10_000, "万") }
        return "\(n)"
    }

    /// 2026-12-16T04:21:33.553Z、2026-12-16T04:59:59.693956+00:00 都认
    static func parseDate(_ s: String) -> Date? {
        if let d = ISO8601DateFormatter.withFraction.date(from: s) ?? ISO8601DateFormatter().date(from: s) { return d }
        let trimmed = s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: trimmed)
    }

    // MARK: 显示

    /// 每家一页（标题是名字、右上角是套餐，两行是 5 小时和本周）；tokens 是今天用了多少，总数写在卡片右上角。
    /// 详情和 Tokens 卡一样：每家三个数字格（5 小时、本周、今日 Tokens）＋按模型的表格
    static func output(claude: Status, codex: Status, now: Date, calendar: Calendar = .current,
                       tokens: [String: TokenStats] = [:], board: TokscaleBoard? = nil) -> PluginOutput {
        var pages: [PluginOutput.Page] = []
        var items: [PluginOutput.DetailItem] = []
        for (name, status) in [("Claude", claude), ("Codex", codex)] {
            let t = tokens[name]
            let todayText = t.map { String(localized: "今 \(compact($0.tokens))") }
            var stats: [PluginOutput.StatCell] = []
            var plan: String?
            var updated: Date?
            switch status {
            case .missing: continue
            case .failed(let msg):
                pages.append(.init(title: name, icon: nil, tint: nil, value: nil, rows: [.init(label: "", value: "", detail: msg)]))
            case .ok(let u):
                plan = u.plan
                updated = u.updated
                // 按模型单独算的（如 Fable）卡片上用过才显示，免得一排 0%；详情里都列
                let onCard = u.windows.filter { $0.scope == nil || $0.used(at: now) > 0 }
                pages.append(.init(title: name, icon: nil, tint: nil, value: u.plan, rows: onCard.map { w in
                    let used = w.used(at: now)
                    return PluginOutput.Row(label: w.scope ?? windowTitle(w.kind), value: "\(Int(used.rounded()))%",
                                            detail: w.resetsAt.map { resetShort($0, now: now, calendar: calendar) },
                                            progress: used / 100,
                                            tint: used >= u.critical ? "red" : used >= u.warning ? "orange" : nil)
                }, note: oldDataNote(u, now: now, calendar: calendar)))
                stats = u.windows.map { w in
                    PluginOutput.StatCell(title: windowTitle(w.kind) + (w.scope.map { " · " + $0 } ?? ""), value: percentText(w, now: now),
                                          sub: w.resetsAt.map { resetText($0, now: now, calendar: calendar) })
                }
            }
            if let t { stats.append(.init(title: String(localized: "今日 Tokens"), value: compact(t.tokens), sub: String(localized: "\(t.messages) 条消息"))) }
            let priced = (t?.cost ?? 0) > 0
            if let t, priced {
                stats.append(.init(title: String(localized: "相当于 API"), value: TokenPricing.text(t.cost),
                                   sub: t.unpriced > 0 ? String(localized: "\(t.unpriced) 条没有价格，未算入") : String(localized: "按官方标价估算")))
            }
            let table = t.flatMap { t -> PluginOutput.Table? in
                let rows = t.models.sorted { $0.value.tokens > $1.value.tokens }.filter { $0.value.tokens > 0 }
                    .map { m -> [String] in
                        var row = [m.key == "?" ? String(localized: "未知模型") : m.key, compact(m.value.tokens), "\(m.value.messages)"]
                        if priced { row.append(TokenPricing.rate(for: m.key) == nil ? "—" : TokenPricing.text(m.value.cost)) }
                        return row
                    }
                var columns = [String(localized: "模型"), "Tokens", String(localized: "消息")]
                if priced { columns.append(String(localized: "API 价格")) }
                return rows.isEmpty ? nil : .init(columns: columns, rows: rows)
            }
            var notes: [String] = []
            if let updated { notes.append(String(localized: "额度 \(timeText(updated, now: now, calendar: calendar)) 更新")) }
            if name == "Codex", case .ok(let u) = status, !u.live { notes.append(String(localized: "没查到最新的 Codex 额度，先显示上次的")) }
            notes.append(String(localized: "Tokens 含缓存读写，从本机记录统计"))
            if priced { notes.append(String(localized: "API 价格按 Anthropic、OpenAI 官方标价估算，订阅不按这个收费")) }
            var warning: String?
            if case .failed(let msg) = status { warning = msg }
            items.append(.init(title: name, subtitle: nil, badge: plan, warning: warning, value: todayText,
                               tint: name == "Claude" ? "#D97857" : "#4094FA", stats: stats.isEmpty ? nil : stats,
                               table: table, note: notes.joined(separator: " · ")))
        }
        if let week = weekItem(tokens: tokens, board: board) { items.append(week) }
        if pages.isEmpty {
            pages = [.init(title: String(localized: "没找到 Claude Code 或 Codex"), icon: nil, tint: nil, value: nil,
                           rows: [.init(label: "", value: "", detail: String(localized: "装好并登录后，这里显示订阅额度用了多少"))])]
        }
        var out = PluginOutput(title: String(localized: "AI 额度"), icon: "gauge.with.needle", pages: pages,
                               detail: items.isEmpty ? nil : .init(items: items))
        let cost = tokens.values.reduce(0) { $0 + $1.cost }
        let week = tokens.values.reduce(0) { $0 + $1.week }
        if week > 0, let p = board?.place(week) { out.badge = String(localized: "周榜第 \(p.rank)") }
        out.trailing = tokens.isEmpty ? nil : String(localized: "今 \(compact(tokens.values.reduce(0) { $0 + $1.tokens }))")
            + (cost > 0 ? " · " + TokenPricing.text(cost) : "")
        return out
    }

    /// 详情最后一项「近 7 天」：两家加起来用了多少，放到 tokscale 周榜上大概第几，进下一档还差多少
    static func weekItem(tokens: [String: TokenStats], board: TokscaleBoard?) -> PluginOutput.DetailItem? {
        let week = tokens.values.reduce(0) { $0 + $1.week }
        guard week > 0 else { return nil }
        let names = ["Claude", "Codex"].filter { (tokens[$0]?.week ?? 0) > 0 }
        var stats = [PluginOutput.StatCell(title: String(localized: "近 7 天"), value: compact(week),
                                           sub: names.joined(separator: " + "))]
        if let p = board?.place(week) {
            stats.append(.init(title: String(localized: "tokscale 周榜"), value: String(localized: "第 \(p.rank) 名"),
                               sub: String(localized: "\(p.total) 人中前 \(p.percent)%")))
            if let r = p.nextRank, let gap = p.gap {
                stats.append(.init(title: String(localized: "进前 \(r) 名还差"), value: compact(gap),
                                   sub: String(localized: "按现在的榜单")))
            }
        } else {
            stats.append(.init(title: String(localized: "tokscale 周榜"), value: String(localized: "暂时读不到"), sub: nil))
        }
        let note = [String(localized: "tokscale 是公开的 AI 用量榜，榜上都是主动上传用量的重度用户"),
                    String(localized: "Knot 只读榜单，不上传你的数据")]
        return .init(title: String(localized: "近 7 天"), subtitle: nil, badge: nil, warning: nil, value: compact(week),
                     tint: "#8E7CC3", stats: stats, table: nil, note: note.joined(separator: " · "))
    }

    /// 不是刚查到的、又超过 10 分钟（错过两次刷新）：卡片上写明是几点的数据
    private static func oldDataNote(_ u: Usage, now: Date, calendar: Calendar) -> String? {
        guard !u.live, let at = u.updated, now.timeIntervalSince(at) > 10 * 60 else { return nil }
        return String(localized: "\(timeText(at, now: now, calendar: calendar)) 的数据")
    }

    static func windowTitle(_ k: Kind) -> String { k == .fiveHour ? String(localized: "5 小时") : String(localized: "本周") }

    static func percentText(_ w: Window, now: Date) -> String { String(localized: "已用 \(Int(w.used(at: now).rounded()))%") }

    /// 一天内说几小时几分后，超过一天说星期几几点
    static func resetText(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let s = d.timeIntervalSince(now)
        if s <= 0 { return String(localized: "已重置") }
        if s < 3600 { return String(localized: "\(max(1, Int((s / 60).rounded(.up)))) 分钟后重置") }
        if s < 86400 {
            let m = Int(s / 60)
            return String(localized: "\(m / 60) 小时 \(m % 60) 分后重置")
        }
        return String(localized: "\(DayText.weekday(d, calendar)) \(hm(d, calendar)) 重置")
    }

    /// 卡片圆环下面的短写法：45 分钟后、4 小时 53 分后、周三 11:42、已重置
    static func resetShort(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let s = d.timeIntervalSince(now)
        if s <= 0 { return String(localized: "已重置") }
        if s < 3600 { return String(localized: "\(max(1, Int((s / 60).rounded(.up)))) 分钟后") }
        if s < 86400 {
            let m = Int(s / 60)
            return String(localized: "\(m / 60) 小时 \(m % 60) 分后")
        }
        return "\(DayText.weekday(d, calendar)) \(hm(d, calendar))"
    }

    private static func timeText(_ d: Date, now: Date, calendar: Calendar) -> String {
        calendar.isDate(d, inSameDayAs: now) ? hm(d, calendar) : DayText.md(d, calendar) + " " + hm(d, calendar)
    }

    private static func hm(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: 读本机

    /// 装没装这两个工具（决定首页要不要自动放这张卡）
    static var toolsInstalled: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: codexHome.appendingPathComponent("sessions").path)
            || fm.fileExists(atPath: fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path)
    }

    static var codexHome: URL {
        if let h = ProcessInfo.processInfo.environment["CODEX_HOME"], !h.isEmpty { return URL(fileURLWithPath: h) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }

    static func load(now: Date = Date()) async throws -> PluginOutput {
        async let claude = loadClaude(now: now)
        async let codex = Task.detached { await loadCodex(now: now) }.value
        let tokens = await Task.detached { todayTokens(now: now) }.value
        let week = tokens.values.reduce(0) { $0 + $1.week }
        let board = week > 0 ? await TokscaleBoard.load(mine: week, now: now) : nil
        return output(claude: await claude, codex: await codex, now: now, tokens: tokens, board: board)
    }

    /// 今天（和近 7 天）两家各用了多少 token：只看 7 天内改过的记录文件，增量读
    static func todayTokens(now: Date) -> [String: TokenStats] {
        let fm = FileManager.default
        let start = TodayTokenCounter.weekStart(now, calendar: .current)
        func changedToday(under dir: URL) -> [URL] {
            guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
            return e.compactMap { $0 as? URL }.filter {
                $0.pathExtension == "jsonl"
                    && ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { $0 >= start } ?? false)
            }
        }
        let claudeDir = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let codexDir = codexHome.appendingPathComponent("sessions")
        var out = TodayTokenCounter.shared.count(claude: changedToday(under: claudeDir), codex: changedToday(under: codexDir), now: now)
        if !fm.fileExists(atPath: claudeDir.path) { out["Claude"] = nil }
        if !fm.fileExists(atPath: codexDir.path) { out["Codex"] = nil }
        return out
    }

    /// codex 按公历日期分文件夹（系统可能设成佛历、和历，不能用 Calendar.current 取年份）
    static func codexDayPath(_ d: Date, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 上次查到的 Codex 额度（只在内存里）
    private static let lastCodex = LastValue<Usage>()

    /// 回复里带着邮箱：不写缓存文件，也不留 cookie
    private static let codexSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()

    static func loadCodex(now: Date) async -> Status {
        await loadCodex(now: now, home: codexHome, last: lastCodex) { req in
            let (data, resp) = try await codexSession.data(for: req)
            return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    /// 用 Codex 自己的登录去查。只读：登录被拒也不替它刷新（刷新会换掉它手里的凭证，把 Codex 弄掉线），
    /// 查不到就用上次查到的和会话记录里的，哪个新用哪个
    static func loadCodex(now: Date, home: URL, last: LastValue<Usage> = LastValue(),
                          send: @Sendable (URLRequest) async throws -> (Data, Int)) async -> Status {
        guard let auth = try? Data(contentsOf: home.appendingPathComponent("auth.json")), let cred = codexCredential(auth) else {
            return loadCodexLog(now: now, home: home)
        }
        var req = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!, timeoutInterval: 10)
        req.setValue("Bearer \(cred.token)", forHTTPHeaderField: "Authorization")
        if let a = cred.account { req.setValue(a, forHTTPHeaderField: "ChatGPT-Account-Id") }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Knot", forHTTPHeaderField: "User-Agent")
        var reason = String(localized: "Codex 额度暂时读不到")
        do {
            let (data, code) = try await send(req)
            if code == 200, let u = parseCodexUsage(data, now: now) {
                last.set(u)
                return .ok(u)
            }
            if code == 401 || code == 403 { reason = String(localized: "Codex 登录过期，打开 Codex 用一下就好") }
            knotLog("ai quota: codex usage http \(code)", level: "warn")
        } catch {
            knotLog("ai quota: codex usage request failed: \(error.localizedDescription)", level: "warn")
        }
        var found = [last.get()].compactMap { $0 }
        if case .ok(let u) = loadCodexLog(now: now, home: home) { found.append(u) }
        guard var u = found.max(by: { ($0.updated ?? .distantPast) < ($1.updated ?? .distantPast) }) else { return .failed(reason) }
        u.live = false
        return .ok(u)
    }

    /// 最近 14 天里最新的一份会话记录，读尾部找最后一条额度
    static func loadCodexLog(now: Date, home: URL) -> Status {
        let fm = FileManager.default
        let sessions = home.appendingPathComponent("sessions")
        guard fm.fileExists(atPath: sessions.path) else { return .missing }
        let cal = Calendar.current
        var files: [(URL, Date)] = []
        for back in 0..<14 {
            guard let day = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            let dir = sessions.appendingPathComponent(codexDayPath(day))
            for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            where f.pathExtension == "jsonl" {
                let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                files.append((f, m))
            }
        }
        for (f, _) in files.sorted(by: { $0.1 > $1.1 }).prefix(5) {
            if let text = tail(f, bytes: 512 * 1024), let u = parseCodex(text) { return .ok(u) }
        }
        return .failed(String(localized: "还没有额度记录，用一次 codex 后显示"))
    }

    private static func tail(_ url: URL, bytes: UInt64) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > bytes ? size - bytes : 0)
        return (try? h.readToEnd()).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Claude Code 用系统的 security 命令存登录，这里也用它读：通常不会弹钥匙串授权框
    /// 网络临时出错（连接断开、接口限流）时先用上次读到的，30 分钟内有效；登录过期这类要用户处理的照样提示
    static func claudeFallback(_ status: Status, transient: Bool, last: Usage?, now: Date) -> Status {
        guard case .failed = status, transient, let last, let at = last.updated, now.timeIntervalSince(at) <= 30 * 60 else { return status }
        return .ok(last)
    }

    /// 上次成功读到的 Claude 额度（只在内存里）
    private static let lastClaude = LastValue<Usage>()

    static func loadClaude(now: Date) async -> Status {
        let (status, transient) = await fetchClaude(now: now)
        if case .ok(let u) = status { lastClaude.set(u) }
        let shown = claudeFallback(status, transient: transient, last: lastClaude.get(), now: now)
        if case .failed = status, case .ok = shown { knotLog("ai quota: claude showing last value") }
        return shown
    }

    /// 读一次；transient = 网络或限流这类等一下就好的错误。网络错误会隔 2 秒再试一次
    private static func fetchClaude(now: Date) async -> (Status, transient: Bool) {
        guard let raw = await Task.detached(operation: { readKeychain(service: "Claude Code-credentials") }).value else { return (.missing, false) }
        guard let cred = claudeCredential(raw) else { return (.failed(String(localized: "读不出 Claude Code 的登录")), false) }
        let expired = String(localized: "Claude Code 登录过期，打开 Claude Code 用一下就好")
        if let e = cred.expires, e <= now { return (.failed(expired), false) }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!, timeoutInterval: 15)
        req.setValue("Bearer \(cred.token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("Knot", forHTTPHeaderField: "User-Agent")
        let unavailable = String(localized: "Claude 额度暂时读不到")
        for attempt in 0..<2 {
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 401 || code == 403 { return (.failed(expired), false) }
                guard code == 200, var u = parseClaude(data, now: now) else {
                    knotLog("ai quota: claude usage http \(code)", level: "warn")
                    return (.failed(unavailable), true)
                }
                u.plan = claudePlan(subscription: cred.subscription, tier: cred.tier)
                return (.ok(u), false)
            } catch {
                knotLog("ai quota: claude usage request failed (try \(attempt + 1)): \(error.localizedDescription)", level: "warn")
                if attempt == 0 { try? await Task.sleep(for: .seconds(2)) }
            }
        }
        return (.failed(unavailable), true)
    }

    private static func readKeychain(service: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service, "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

extension ISO8601DateFormatter {
    /// 带毫秒的 ISO 8601
    nonisolated(unsafe) static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

/// 今天和近 7 天的 token：按天存下统计结果（Application Support/Knot/token-usage.json），记住每个记录文件读到哪。
/// 记录文件只会往后追加，所以重启、换一天都只读新加的部分；只有第一次要把 7 天的记录完整读一遍。
/// 一块一块读（每块 4 MB），最后没写完的半行留到下次
final class TodayTokenCounter: @unchecked Sendable {
    static let shared = TodayTokenCounter(store: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Knot/token-usage.json"))

    /// 存档：只有数字和记录文件的路径，没有对话内容
    struct Ledger: Codable {
        /// 一个记录文件读到哪；Codex 还要记上次的累计数和模型，才能接着算增量
        struct Mark: Codable { var offset: UInt64 = 0; var codexLast = 0; var codexParts = [0, 0, 0, 0]; var codexModel: String? }
        struct Day: Codable { var claude = AIQuota.TokenStats(); var codex = AIQuota.TokenStats() }
        var version = 1
        var files: [String: Mark] = [:]
        /// yyyy-MM-dd → 那天的统计
        var days: [String: Day] = [:]
        /// yyyy-MM-dd → 那天算过的 Claude 回复（消息 id＋请求 id 的哈希），去重用
        var seen: [String: Set<UInt64>] = [:]
        /// 金额是按哪一版价格表算的（TokenPricing.revision）；老存档没有这一项
        var pricing: Int? = nil
    }

    private let store: URL?
    private let lock = NSLock()
    private var ledger: Ledger?

    /// store 为 nil 时只在内存里（测试用）
    init(store: URL? = nil) { self.store = store }

    /// 近 7 天从哪天 0 点算起（含今天）
    static func weekStart(_ now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? calendar.startOfDay(for: now)
    }

    static func dayKey(_ d: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 去重用的 64 位哈希（FNV-1a，跨启动稳定）
    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }

    func count(claude: [URL], codex: [URL], now: Date, calendar: Calendar = .current) -> [String: AIQuota.TokenStats] {
        lock.lock(); defer { lock.unlock() }
        var l = ledger ?? load()
        // 换过价格表：金额按新价重算，要把还在的记录重读一遍
        var old: Ledger?
        if l.pricing != TokenPricing.revision {
            if !l.days.isEmpty { old = l; l = Ledger() }
            l.pricing = TokenPricing.revision
        }
        let from = Self.weekStart(now, calendar: calendar)
        let keep = Set((0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }.map { Self.dayKey($0, calendar) })
        var changed = false
        let reader = LogReader()
        for url in claude { changed = advance(url, codex: false, from: from, calendar: calendar, reader: reader, ledger: &l) || changed }
        for url in codex { changed = advance(url, codex: true, from: from, calendar: calendar, reader: reader, ledger: &l) || changed }
        // 重读出来的比存档少，说明那天有记录文件已经删了：那一天整个用旧数
        for (day, was) in old?.days ?? [:] {
            var d = l.days[day] ?? Ledger.Day()
            if d.claude.tokens < was.claude.tokens { d.claude = was.claude; l.seen[day, default: []].formUnion(old?.seen[day] ?? []) }
            if d.codex.tokens < was.codex.tokens { d.codex = was.codex }
            l.days[day] = d
            changed = true
        }
        // 7 天以前的、已经不在列表里的文件（7 天没改过）不再留
        let live = Set((claude + codex).map(\.path))
        let before = (l.days.count, l.seen.count, l.files.count)
        l.days = l.days.filter { keep.contains($0.key) }
        l.seen = l.seen.filter { keep.contains($0.key) }
        l.files = l.files.filter { live.contains($0.key) }
        if before != (l.days.count, l.seen.count, l.files.count) { changed = true }
        ledger = l
        if changed { save(l) }
        let today = Self.dayKey(now, calendar)
        var c = l.days[today]?.claude ?? AIQuota.TokenStats()
        var x = l.days[today]?.codex ?? AIQuota.TokenStats()
        c.week = keep.reduce(0) { $0 + (l.days[$1]?.claude.tokens ?? 0) }
        x.week = keep.reduce(0) { $0 + (l.days[$1]?.codex.tokens ?? 0) }
        return ["Claude": c, "Codex": x]
    }

    func bytesReadForTesting(_ url: URL) -> Int {
        lock.lock(); defer { lock.unlock() }
        return Int(ledger?.files[url.path]?.offset ?? 0)
    }

    private func load() -> Ledger {
        guard let store, let data = try? Data(contentsOf: store),
              let l = try? JSONDecoder().decode(Ledger.self, from: data), l.version == Ledger().version else { return Ledger() }
        return l
    }

    private func save(_ l: Ledger) {
        guard let store, let data = try? JSONEncoder().encode(l) else { return }
        try? FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: store, options: .atomic)
    }

    /// 读一个文件新加的部分，算进按天的统计；返回有没有改动
    private func advance(_ url: URL, codex: Bool, from: Date, calendar: Calendar, reader: LogReader, ledger l: inout Ledger) -> Bool {
        var m = l.files[url.path] ?? Ledger.Mark()
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        if size < m.offset { m = Ledger.Mark() }   // 文件被截短了：从头来
        guard size > m.offset else {
            if l.files[url.path] == nil { l.files[url.path] = m; return true }
            return false
        }
        try? h.seek(toOffset: m.offset)
        var acc = AIQuota.CodexAcc()
        acc.last = m.codexLast; acc.parts = m.codexParts; acc.model = m.codexModel
        m.offset += reader.forEachLine(of: h, containing: codex ? ["\"total_token_usage\"", "\"turn_context\""] : ["\"type\":\"assistant\""]) { line in
            if codex {
                if let d = AIQuota.codexDelta(line, into: &acc), d.date >= from {
                    l.days[Self.dayKey(d.date, calendar), default: Ledger.Day()].codex.add(d.tokens, model: d.model, cost: d.cost)
                }
            } else if let e = AIQuota.claudeParse(line, accept: { $0 >= from }) {
                let day = Self.dayKey(e.date, calendar)
                if let key = e.key { guard l.seen[day, default: []].insert(Self.hash(key)).inserted else { return } }
                l.days[day, default: Ledger.Day()].claude.add(e.tokens, model: e.model, cost: e.cost)
            }
        }
        m.codexLast = acc.last; m.codexParts = acc.parts; m.codexModel = acc.model
        l.files[url.path] = m
        return true
    }
}

/// 线程安全地记住一个值
final class LastValue<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T?
    func get() -> T? { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ v: T) { lock.lock(); value = v; lock.unlock() }
}
