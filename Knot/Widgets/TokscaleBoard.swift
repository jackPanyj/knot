import Foundation

/// tokscale.ai 的公开周榜（最近 7 天按 token 排）：只读，不登录，不上传任何东西。
/// 榜单一页 100 人，从第一页往下读，读到有人比我少就够算名次了
struct TokscaleBoard: Equatable, Sendable {
    /// 读到的每个人近 7 天的 token，从多到少
    var tokens: [Int]
    /// 榜上一共多少人
    var total: Int
    /// 整个榜都读完了
    var complete: Bool
    var fetched: Date

    struct Place: Equatable, Sendable {
        var rank: Int
        var total: Int
        /// 排在前百分之几（往上取整）
        var percent: Int
        /// 下一档（前 10 / 50 / 100 / 200 / 500 …）和进这一档还差多少 token
        var nextRank: Int?
        var gap: Int?
    }

    /// 榜单接口的一页
    static func page(_ data: Data) -> (tokens: [Int], total: Int, hasNext: Bool)? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let users = obj["users"] as? [[String: Any]],
              let pg = obj["pagination"] as? [String: Any],
              let total = (pg["totalUsers"] as? NSNumber)?.intValue else { return nil }
        let tokens = users.compactMap { ($0["totalTokens"] as? NSNumber)?.int64Value }.map { Int($0) }
        return (tokens, total, (pg["hasNext"] as? Bool) ?? false)
    }

    /// 比我多的人数 + 1（并列不算在前面）；读到的人都比我多、榜还没读完时不知道名次
    func place(_ mine: Int) -> Place? {
        let above = tokens.filter { $0 > mine }.count
        guard above < tokens.count || complete else { return nil }
        let rank = above + 1
        let total = max(self.total, rank)
        let percent = Int((Double(rank) / Double(total) * 100).rounded(.up))
        let next = [1000, 500, 200, 100, 50, 10].first { $0 < rank && $0 <= tokens.count }
        return Place(rank: rank, total: total, percent: percent, nextRank: next,
                     gap: next.map { tokens[$0 - 1] - mine + 1 })
    }

    /// 网页上的周榜
    static let leaderboardURL = URL(string: "https://tokscale.ai/leaderboard?period=week")!

    // MARK: 读榜单

    private static let cache = LastValue<TokscaleBoard>()

    /// 6 小时内读过、而且够算名次就用缓存；读不到时 1 天内的旧榜单也能凑合
    static func load(mine: Int, now: Date) async -> TokscaleBoard? {
        let cached = cache.get()
        if let c = cached, now.timeIntervalSince(c.fetched) < 6 * 3600, c.place(mine) != nil { return c }
        if let fresh = await fetch(mine: mine, now: now) { cache.set(fresh); return fresh }
        if let c = cached, now.timeIntervalSince(c.fetched) < 86400 { return c }
        return nil
    }

    private static func fetch(mine: Int, now: Date) async -> TokscaleBoard? {
        var board = TokscaleBoard(tokens: [], total: 0, complete: false, fetched: now)
        for n in 1...20 {
            guard let p = await page(n) else { return nil }
            board.tokens += p.tokens
            board.total = p.total
            board.complete = !p.hasNext || p.tokens.isEmpty
            if board.complete || board.place(mine) != nil { return board }
        }
        return board.place(mine) != nil ? board : nil
    }

    /// 一页；网络断了隔 2 秒再试一次
    private static func page(_ n: Int) async -> (tokens: [Int], total: Int, hasNext: Bool)? {
        let url = URL(string: "https://tokscale.ai/api/leaderboard?period=week&sortBy=tokens&limit=100&page=\(n)")!
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Knot", forHTTPHeaderField: "User-Agent")
        for attempt in 0..<2 {
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200, let p = page(data) else {
                    knotLog("tokscale: leaderboard http \(code)", level: "warn")
                    return nil
                }
                return p
            } catch {
                knotLog("tokscale: leaderboard request failed (try \(attempt + 1)): \(error.localizedDescription)", level: "warn")
                if attempt == 0 { try? await Task.sleep(for: .seconds(2)) }
            }
        }
        return nil
    }
}
