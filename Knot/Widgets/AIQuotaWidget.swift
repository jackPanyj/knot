import Foundation

/// 内置小组件「AI 额度」：Claude Code 和 Codex 订阅的 5 小时、每周额度还剩多少。
/// Codex 读本机会话记录里的 rate_limits（不联网，用过 codex 才会更新）；
/// Claude 用 Claude Code 存在钥匙串里的登录去问 Anthropic 的用量接口（接口没公开文档，变了要跟着改）。
/// 只读，不刷新、不改写任何登录凭证。
enum AIQuota {
    enum Kind: Equatable, Sendable { case fiveHour, weekly }

    struct Window: Equatable, Sendable {
        var kind: Kind
        var usedPercent: Double
        var resetsAt: Date?
        var remaining: Double { max(0, min(100, 100 - usedPercent)) }
    }

    struct Usage: Equatable, Sendable {
        var windows: [Window]
        var updated: Date?
        func window(_ k: Kind) -> Window? { windows.first { $0.kind == k } }
    }

    enum Status: Equatable, Sendable {
        case ok(Usage)
        /// 没装这个工具：不显示
        case missing
        case failed(String)
    }

    struct Credential: Equatable { var token: String; var expires: Date? }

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
            return Usage(windows: windows, updated: (obj["timestamp"] as? String).flatMap(parseDate))
        }
        return nil
    }

    /// Anthropic 用量接口的 five_hour / seven_day
    static func parseClaude(_ data: Data, now: Date) -> Usage? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var windows: [Window] = []
        for (key, kind) in [("five_hour", Kind.fiveHour), ("seven_day", Kind.weekly)] {
            guard let w = obj[key] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue else { continue }
            windows.append(Window(kind: kind, usedPercent: used, resetsAt: (w["resets_at"] as? String).flatMap(parseDate)))
        }
        return windows.isEmpty ? nil : Usage(windows: windows, updated: now)
    }

    /// Claude Code 钥匙串条目里的 JSON
    static func claudeCredential(_ raw: String) -> Credential? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let o = obj["claudeAiOauth"] as? [String: Any], let token = o["accessToken"] as? String, !token.isEmpty else { return nil }
        let exp = (o["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return Credential(token: token, expires: exp)
    }

    /// 2026-12-16T04:21:33.553Z、2026-12-16T04:59:59.693956+00:00 都认
    static func parseDate(_ s: String) -> Date? {
        if let d = ISO8601DateFormatter.withFraction.date(from: s) ?? ISO8601DateFormatter().date(from: s) { return d }
        let trimmed = s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: trimmed)
    }

    // MARK: 显示

    static func output(claude: Status, codex: Status, now: Date, calendar: Calendar = .current) -> PluginOutput {
        var rows: [PluginOutput.Row] = []
        var items: [PluginOutput.DetailItem] = []
        for (name, status) in [("Claude", claude), ("Codex", codex)] {
            switch status {
            case .missing: continue
            case .failed(let msg):
                rows.append(.init(label: name, value: "—", detail: msg))
                items.append(.init(title: name, warning: msg))
            case .ok(let u):
                let five = u.window(.fiveHour), week = u.window(.weekly)
                let main = five ?? week
                let minRemaining = u.windows.map(\.remaining).min() ?? 100
                var detail: [String] = []
                if five != nil, let week { detail.append(String(localized: "每周剩 \(Int(week.remaining.rounded()))%")) }
                if let r = main?.resetsAt { detail.append(resetText(r, now: now, calendar: calendar)) }
                rows.append(.init(label: name, value: main.map { percentText($0) } ?? "—",
                                  detail: detail.joined(separator: " · "),
                                  progress: main.map { $0.remaining / 100 },
                                  tint: minRemaining < 5 ? "red" : minRemaining < 20 ? "orange" : nil))
                let stats = u.windows.map { w in
                    PluginOutput.StatCell(title: w.kind == .fiveHour ? String(localized: "5 小时") : String(localized: "每周"),
                                          value: percentText(w), sub: w.resetsAt.map { resetText($0, now: now, calendar: calendar) })
                }
                let updated = u.updated.map { String(localized: "\(timeText($0, now: now, calendar: calendar)) 更新") }
                items.append(.init(title: name, subtitle: updated, stats: stats,
                                   note: name == "Codex" ? String(localized: "Codex 的额度来自本机会话记录，用过 codex 之后才会更新") : nil))
            }
        }
        if rows.isEmpty {
            rows = [.init(label: String(localized: "没找到 Claude Code 或 Codex"), value: "", detail: String(localized: "装好并登录后，这里显示订阅额度还剩多少"))]
        }
        return PluginOutput(title: String(localized: "AI 额度"), icon: "gauge.with.needle",
                            pages: [.init(title: String(localized: "AI 额度"), icon: "gauge.with.needle", rows: rows)],
                            detail: items.isEmpty ? nil : .init(items: items))
    }

    static func percentText(_ w: Window) -> String { String(localized: "剩 \(Int(w.remaining.rounded()))%") }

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
        async let codex = Task.detached { loadCodex(now: now) }.value
        return output(claude: await claude, codex: await codex, now: now)
    }

    /// 最近 14 天里最新的一份会话记录，读尾部找最后一条额度
    static func loadCodex(now: Date) -> Status {
        let fm = FileManager.default
        let sessions = codexHome.appendingPathComponent("sessions")
        guard fm.fileExists(atPath: sessions.path) else { return .missing }
        let cal = Calendar.current
        var files: [(URL, Date)] = []
        for back in 0..<14 {
            guard let day = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: day)
            let dir = sessions.appendingPathComponent(String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0))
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
    static func loadClaude(now: Date) async -> Status {
        guard let raw = await Task.detached(operation: { readKeychain(service: "Claude Code-credentials") }).value else { return .missing }
        guard let cred = claudeCredential(raw) else { return .failed(String(localized: "读不出 Claude Code 的登录")) }
        let expired = String(localized: "Claude Code 登录过期，打开 Claude Code 用一下就好")
        if let e = cred.expires, e <= now { return .failed(expired) }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!, timeoutInterval: 15)
        req.setValue("Bearer \(cred.token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("Knot", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 || code == 403 { return .failed(expired) }
            guard code == 200, let u = parseClaude(data, now: now) else {
                knotLog("ai quota: claude usage http \(code)", level: "warn")
                return .failed(String(localized: "Claude 额度暂时读不到"))
            }
            return .ok(u)
        } catch {
            return .failed(String(localized: "Claude 额度暂时读不到"))
        }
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
