import AppKit
import EventKit
import Foundation

struct CalEvent: Sendable {
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var calendar: String
    var color: String?
}

/// 日历卡：读系统日历（Google、Outlook 账号加到系统日历里的也算）
enum CalendarWidget {
    static let permissionOutput = PluginOutput(
        title: String(localized: "日历"),
        pages: [.init(title: String(localized: "日历"), icon: "calendar", tint: "red", value: nil, chart: nil,
                      stat: .init(text: String(localized: "需要日历权限"), subtitle: String(localized: "点这里去 系统设置 → 隐私与安全性 → 日历，打开 Knot")), rows: nil)],
        open: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"))

    private static func onDay(_ e: CalEvent, _ day: Date, _ cal: Calendar) -> Bool {
        let s = cal.startOfDay(for: day), t = cal.date(byAdding: .day, value: 1, to: s)!
        return e.start < t && e.end > s
    }

    private static func sorted(_ es: [CalEvent]) -> [CalEvent] {
        es.sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }

    private static func time(_ e: CalEvent, _ cal: Calendar) -> String { e.allDay ? String(localized: "全天") : DayText.hm(e.start, cal) }

    static func output(events: [CalEvent], holidays: [Holidays.Event] = [], now: Date, calendar cal: Calendar = .current) -> PluginOutput {
        let today = sorted(events.filter { onDay($0, now, cal) })
        let upcoming = today.filter { $0.allDay || $0.end > now }
        let tomorrowDate = cal.date(byAdding: .day, value: 1, to: now)!
        let tomorrow = sorted(events.filter { onDay($0, tomorrowDate, cal) })

        let page: PluginOutput.Page
        if upcoming.isEmpty {
            let sub = tomorrow.first.map { String(localized: "明天 \(tomorrow.count) 项 · \(time($0, cal)) \($0.title)") } ?? String(localized: "明天也没有")
            page = .init(title: String(localized: "日历"), icon: "calendar", tint: "red", value: today.isEmpty ? nil : String(localized: "今天 \(today.count) 项"),
                         chart: nil, stat: .init(text: String(localized: "今天没日程"), subtitle: sub), rows: nil)
        } else {
            page = .init(title: String(localized: "日历"), icon: "calendar", tint: "red", value: String(localized: "今天 \(today.count) 项"), chart: nil, stat: nil,
                         rows: upcoming.map { .init(label: $0.title, value: time($0, cal), detail: nil, progress: nil, tint: $0.color) })
        }

        let items: [PluginOutput.DetailItem] = (0..<7).map { k in
            let d = cal.date(byAdding: .day, value: k, to: now)!
            let es = sorted(events.filter { onDay($0, d, cal) })
            // 周六 · 冬月十一 · 冬至
            let sub = ([DayText.weekday(d, cal), Lunar.text(d, calendar: cal)] + Holidays.festivals(holidays, on: d, calendar: cal))
                .filter { !$0.isEmpty }.joined(separator: " · ")
            let mark: String? = switch Holidays.mark(holidays, on: d, calendar: cal) {
            case .off?: String(localized: "放假")
            case .work?: String(localized: "调休上班")
            default: nil
            }
            let note = ([mark] + [es.isEmpty ? String(localized: "没有日程") : nil]).compactMap { $0 }.joined(separator: " · ")
            return .init(title: DayText.md(d, cal), subtitle: sub,
                         badge: DayText.badge(d, now: now, cal) ?? Holidays.mark(holidays, on: d, calendar: cal).map { $0 == .off ? String(localized: "休") : String(localized: "班") },
                         warning: nil, value: String(localized: "\(es.count) 项"), tint: nil, stats: nil,
                         table: es.isEmpty ? nil : .init(columns: [String(localized: "时间"), String(localized: "日程"), String(localized: "日历")], rows: es.map { [time($0, cal), $0.title, $0.calendar] }),
                         note: note.isEmpty ? nil : note)
        }
        return PluginOutput(title: String(localized: "日历"), icon: "calendar", tint: "red", pages: [page], detail: .init(items: items))
    }

    /// 详情里每天带上天气（天气卡的 7 天预报按日期对上）：列表右边换成最低～最高，
    /// 右边先放天气、最高、最低、降水概率（今天多一个现在的温度），日程照旧在下面。卡片本身不变
    static func withWeather(_ out: PluginOutput, weather: PluginOutput?) -> PluginOutput {
        guard let weather, let wItems = weather.detail?.items, var items = out.detail?.items else { return out }
        let byDay = Dictionary(wItems.map { ($0.title, $0) }, uniquingKeysWith: { a, _ in a })
        let nowTemp = weather.pages.first?.stat?.text
        for i in items.indices {
            guard let w = byDay[items[i].title] else { continue }
            var stats: [PluginOutput.StatCell] = []
            if items[i].badge == String(localized: "今天"), let t = nowTemp { stats.append(.init(title: String(localized: "现在"), value: t, sub: nil)) }
            stats.append(.init(title: String(localized: "天气"), value: w.note ?? "—", sub: nil))
            stats += w.stats ?? []
            items[i].stats = stats + (items[i].stats ?? [])
            if let range = w.value { items[i].value = range }
        }
        var merged = out
        merged.detail?.items = items
        return merged
    }

    nonisolated(unsafe) private static let store = EKEventStore()

    /// 第一次用会弹系统的日历授权；拒绝了就显示一张去设置的卡
    static func load(now: Date = Date()) async throws -> PluginOutput {
        let holidays = await MainActor.run { HolidayStore.shared.events }
        // 没有日历权限：卡片照样显示日期、农历、节假日；详情是 7 天的节假日，卡片上有一行去开权限
        var noAccess = output(events: [], holidays: holidays, now: now)
        noAccess.pages = permissionOutput.pages
        noAccess.open = permissionOutput.open
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: break
        case .notDetermined:
            guard (try? await store.requestFullAccessToEvents()) == true else { return noAccess }
        default: return noAccess
        }
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 8, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: pred).map { e in
            CalEvent(title: e.title ?? String(localized: "（无标题）"), start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                     calendar: e.calendar?.title ?? "", color: e.calendar?.color.flatMap(hex))
        }
        return output(events: events, holidays: holidays, now: now)
    }

    private static func hex(_ c: NSColor) -> String? {
        guard let s = c.usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int(s.redComponent * 255), Int(s.greenComponent * 255), Int(s.blueComponent * 255))
    }
}
