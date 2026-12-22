import Foundation

/// 中国大陆的节假日和调休：用苹果日历自带的那份节假日日历（系统「日历」App 里看到的就是它），
/// 放假（WORK-HOLIDAY）、调休上班（ALTERNATE-WORKDAY）都标好了，还带节日和二十四节气。网址苹果没写进公开文档，变了要跟着改
enum Holidays {
    static let url = URL(string: "https://calendars.icloud.com/holidays/cn_zh.ics")!

    struct Event: Equatable, Sendable {
        enum Kind: Sendable { case off, work, festival }
        var name: String
        /// 当天零点；end 是结束那天的零点（不含）
        var start: Date
        var end: Date
        var kind: Kind

        func days(_ cal: Calendar) -> Int { cal.dateComponents([.day], from: start, to: end).day ?? 1 }
    }

    /// 解析 .ics：每个 VEVENT 取开始、结束、名字、类型；每年重复的节日（RRULE:FREQ=YEARLY;COUNT=n）展开
    static func parse(_ text: String, calendar cal: Calendar = .current) -> [Event] {
        var out: [Event] = []
        var cur: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "BEGIN:VEVENT" { cur = [:]; continue }
            if line == "END:VEVENT" {
                out += event(cur, cal)
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].split(separator: ";").first.map(String.init) ?? ""
            cur[key] = String(line[line.index(after: colon)...])
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func event(_ f: [String: String], _ cal: Calendar) -> [Event] {
        guard let s = f["DTSTART"].flatMap({ date($0, cal) }), var name = f["SUMMARY"] else { return [] }
        let kind: Event.Kind = switch f["X-APPLE-SPECIAL-DAY"] {
        case "WORK-HOLIDAY": .off
        case "ALTERNATE-WORKDAY": .work
        default: .festival
        }
        for suffix in ["（休）", "（班）"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
        let e = f["DTEND"].flatMap { date($0, cal) } ?? cal.date(byAdding: .day, value: 1, to: s)!
        var years = 1
        if let r = f["RRULE"], r.contains("FREQ=YEARLY"),
           let c = r.split(separator: ";").first(where: { $0.hasPrefix("COUNT=") }).flatMap({ Int($0.dropFirst(6)) }) { years = c }
        return (0..<years).map { y in
            Event(name: name, start: cal.date(byAdding: .year, value: y, to: s)!, end: cal.date(byAdding: .year, value: y, to: e)!, kind: kind)
        }
    }

    /// 20270101 → 那天零点
    private static func date(_ s: String, _ cal: Calendar) -> Date? {
        let d = s.prefix(8)
        guard d.count == 8, let y = Int(d.prefix(4)), let m = Int(d.dropFirst(4).prefix(2)), let day = Int(d.suffix(2)) else { return nil }
        var gregorian = Calendar(identifier: .gregorian)   // 文件里是公历，系统历法可能是佛历、和历
        gregorian.timeZone = cal.timeZone
        return gregorian.date(from: DateComponents(year: y, month: m, day: day))
    }

    // MARK: 查询

    struct Upcoming: Equatable {
        var name: String
        var days: Int
        /// 还有几天开始（正在放假时为 0）
        var daysUntil: Int
        var ongoing: Bool
        /// 正在放假时还剩几天（含今天）
        var daysLeft: Int
    }

    /// 下一个（或正在放的）假期
    static func nextHoliday(_ es: [Event], now: Date, calendar cal: Calendar = .current) -> Upcoming? {
        let today = cal.startOfDay(for: now)
        guard let e = es.filter({ $0.kind == .off && $0.end > today }).min(by: { $0.start < $1.start }) else { return nil }
        let ongoing = e.start <= today
        return Upcoming(name: e.name, days: e.days(cal),
                        daysUntil: ongoing ? 0 : cal.dateComponents([.day], from: today, to: e.start).day ?? 0,
                        ongoing: ongoing,
                        daysLeft: ongoing ? cal.dateComponents([.day], from: today, to: e.end).day ?? 0 : 0)
    }

    /// within 天内（从今天起）的调休上班日
    static func workdays(_ es: [Event], now: Date, within days: Int, calendar cal: Calendar = .current) -> [Date] {
        let today = cal.startOfDay(for: now)
        let limit = cal.date(byAdding: .day, value: days, to: today)!
        return es.filter { $0.kind == .work && $0.start >= today && $0.start < limit }.map(\.start)
    }

    /// 那天是什么节日、节气（不含放假 / 上班标记）
    static func festivals(_ es: [Event], on day: Date, calendar cal: Calendar = .current) -> [String] {
        let d = cal.startOfDay(for: day)
        var names: [String] = []
        for e in es where e.kind == .festival && e.start <= d && e.end > d && !names.contains(e.name) { names.append(e.name) }
        return names
    }

    /// 那天是放假（休）还是调休上班（班）
    static func mark(_ es: [Event], on day: Date, calendar cal: Calendar = .current) -> Event.Kind? {
        let d = cal.startOfDay(for: day)
        return es.first { $0.kind != .festival && $0.start <= d && $0.end > d }?.kind
    }

    // MARK: 文字

    static func holidayText(_ u: Upcoming) -> String {
        if u.ongoing { return String(localized: "\(u.name)放假中 · 还剩 \(u.daysLeft) 天") }
        if u.daysUntil == 1 { return String(localized: "\(u.name) · 明天开始 · 放 \(u.days) 天") }
        return String(localized: "\(u.name) · \(u.daysUntil) 天后 · 放 \(u.days) 天")
    }

    static func workdayText(_ d: Date, now: Date, calendar cal: Calendar = .current) -> String {
        let wd = DayText.weekday(d, cal)
        if cal.isDate(d, inSameDayAs: now) { return String(localized: "今天（\(wd)）要上班") }
        if cal.isDate(d, inSameDayAs: cal.date(byAdding: .day, value: 1, to: now)!) { return String(localized: "明天（\(wd)）要上班") }
        return String(localized: "\(DayText.md(d, cal)) \(wd)要上班")
    }
}

/// 农历：正月初一、闰六月初六、丙午年（用系统的中国农历历法算）
enum Lunar {
    private static let months = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]

    static func dayName(_ d: Int) -> String {
        let digits = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        switch d {
        case 1...10: return "初" + (d == 10 ? "十" : digits[d])
        case 11...19: return "十" + digits[d - 10]
        case 20: return "二十"
        case 21...29: return "廿" + digits[d - 20]
        case 30: return "三十"
        default: return "\(d)"
        }
    }

    private static func chinese(_ cal: Calendar) -> Calendar {
        var c = Calendar(identifier: .chinese)
        c.timeZone = cal.timeZone
        return c
    }

    static func text(_ date: Date, calendar cal: Calendar = .current) -> String {
        let c = chinese(cal)
        let comps = c.dateComponents([.month, .day, .isLeapMonth], from: date)
        guard let m = comps.month, let d = comps.day, (1...12).contains(m) else { return "" }
        return (comps.isLeapMonth == true ? "闰" : "") + months[m - 1] + dayName(d)
    }

    /// 干支年：丙午年
    static func year(_ date: Date, calendar cal: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.calendar = chinese(cal)
        f.timeZone = cal.timeZone
        f.dateFormat = "U"
        return f.string(from: date) + "年"
    }
}

/// 节假日数据：缓存在 Application Support/Knot/holidays-cn.ics，超过 7 天才联网更新，联网失败继续用旧的
@MainActor
final class HolidayStore: ObservableObject {
    static let shared = HolidayStore()

    @Published private(set) var events: [Holidays.Event] = []
    private let file: URL
    private let fetch: @MainActor () async throws -> Data
    private var refreshing = false

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Knot"),
         fetch: @escaping @MainActor () async throws -> Data = {
             let (data, resp) = try await URLSession.shared.data(from: Holidays.url)
             guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
             return data
         }) {
        file = directory.appendingPathComponent("holidays-cn.ics")
        self.fetch = fetch
        if let text = try? String(contentsOf: file, encoding: .utf8) { events = Holidays.parse(text) }
    }

    private var cacheDate: Date? { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }

    func refreshIfNeeded(now: Date = Date()) async {
        if let d = cacheDate, now.timeIntervalSince(d) < 7 * 86400, !events.isEmpty { return }
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let data = try await fetch()
            guard let text = String(data: data, encoding: .utf8), text.contains("BEGIN:VEVENT") else { throw URLError(.cannotParseResponse) }
            let parsed = Holidays.parse(text)
            guard !parsed.isEmpty else { throw URLError(.cannotParseResponse) }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            events = parsed
            knotLog("holidays: updated, \(parsed.count) events")
        } catch {
            knotLog("holidays: update failed, keep cache: \(error.localizedDescription)", level: "warn")
        }
    }
}
