import Testing
import Foundation
@testable import Knot

/// 节假日（苹果的中国大陆节假日日历）和农历
struct HolidaysTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    /// 摘自苹果日历的真实格式：放假带 DTEND 跨几天、只有一天的不带 DTEND、调休上班、节日、每年重复的节日
    let ics = """
    BEGIN:VCALENDAR
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20270101
    DTEND;VALUE=DATE:20270104
    SUMMARY;LANGUAGE=zh_CN:元旦（休）
    X-APPLE-SPECIAL-DAY:WORK-HOLIDAY
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20270131
    SUMMARY;LANGUAGE=zh_CN:春节（班）
    X-APPLE-SPECIAL-DAY:ALTERNATE-WORKDAY
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20270205
    DTEND;VALUE=DATE:20270214
    SUMMARY;LANGUAGE=zh_CN:春节（休）
    X-APPLE-SPECIAL-DAY:WORK-HOLIDAY
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20270609
    SUMMARY;LANGUAGE=zh_CN:端午节（休）
    X-APPLE-SPECIAL-DAY:WORK-HOLIDAY
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20261222
    SUMMARY;LANGUAGE=zh_CN:冬至
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20250308
    RRULE:FREQ=YEARLY;COUNT=5
    SUMMARY;LANGUAGE=zh_CN:妇女节
    END:VEVENT
    END:VCALENDAR
    """

    @Test func parses() {
        let es = Holidays.parse(ics, calendar: cal)
        let off = es.filter { $0.kind == .off }
        #expect(off.map(\.name) == ["元旦", "春节", "端午节"])
        #expect(off[0].days(cal) == 3)
        #expect(off[1].days(cal) == 9)
        #expect(off[2].days(cal) == 1)                    // 没有 DTEND 就是一天
        #expect(es.filter { $0.kind == .work }.map(\.name) == ["春节"])
        #expect(es.filter { $0.name == "妇女节" }.count == 5)  // 每年重复的展开成 5 年
    }

    /// 下一个假期：还有几天、放几天；正在放假时说还剩几天
    @Test func nextHoliday() throws {
        let es = Holidays.parse(ics, calendar: cal)
        let a = try #require(Holidays.nextHoliday(es, now: day(2026, 12, 19), calendar: cal))
        #expect(a.name == "元旦" && a.daysUntil == 13 && a.days == 3 && !a.ongoing)
        let b = try #require(Holidays.nextHoliday(es, now: day(2027, 2, 7), calendar: cal))
        #expect(b.name == "春节" && b.ongoing && b.daysLeft == 7)       // 2/7～2/13 还剩 7 天
        #expect(Holidays.nextHoliday(es, now: day(2027, 6, 10), calendar: cal) == nil)
    }

    /// 两周内的调休上班日
    @Test func workdays() {
        let es = Holidays.parse(ics, calendar: cal)
        #expect(Holidays.workdays(es, now: day(2027, 1, 20), within: 14, calendar: cal).map { cal.component(.day, from: $0) } == [31])
        #expect(Holidays.workdays(es, now: day(2027, 1, 1), within: 14, calendar: cal).isEmpty)
    }

    /// 今天是什么节日 / 节气
    @Test func festivalsToday() {
        let es = Holidays.parse(ics, calendar: cal)
        #expect(Holidays.festivals(es, on: day(2026, 12, 22), calendar: cal) == ["冬至"])
        #expect(Holidays.festivals(es, on: day(2028, 3, 8), calendar: cal) == ["妇女节"])
        #expect(Holidays.festivals(es, on: day(2026, 12, 23), calendar: cal).isEmpty)
    }

    /// 卡片上的两行字
    @Test func lines() throws {
        let es = Holidays.parse(ics, calendar: cal)
        let a = try #require(Holidays.nextHoliday(es, now: day(2026, 12, 19), calendar: cal))
        #expect(Holidays.holidayText(a) == "元旦 · 13 天后 · 放 3 天")
        let b = try #require(Holidays.nextHoliday(es, now: day(2027, 2, 7), calendar: cal))
        #expect(Holidays.holidayText(b) == "春节放假中 · 还剩 7 天")
        let c = try #require(Holidays.nextHoliday(es, now: day(2026, 12, 31), calendar: cal))
        #expect(Holidays.holidayText(c) == "元旦 · 明天开始 · 放 3 天")
        #expect(Holidays.workdayText(day(2027, 1, 31), now: day(2027, 1, 20), calendar: cal) == "01-31 周日要上班")
        #expect(Holidays.workdayText(day(2027, 1, 31), now: day(2027, 1, 30), calendar: cal) == "明天（周日）要上班")
    }

    /// 农历：月份、初一～三十、闰月、干支年
    @Test func lunar() {
        #expect(Lunar.text(day(2026, 2, 17), calendar: cal) == "正月初一")
        #expect(Lunar.text(day(2026, 12, 19), calendar: cal) == "冬月十一")
        #expect(Lunar.text(day(2027, 2, 5), calendar: cal) == "腊月廿九")
        #expect(Lunar.dayName(10) == "初十" && Lunar.dayName(20) == "二十" && Lunar.dayName(21) == "廿一" && Lunar.dayName(30) == "三十")
        #expect(Lunar.year(day(2026, 12, 19), calendar: cal) == "丙午年")
        #expect(Lunar.text(day(2025, 7, 30), calendar: cal) == "闰六月初六")
    }
}

/// 节假日数据：本机缓存一份，超过 7 天再联网更新；联网失败继续用旧的
@MainActor
struct HolidayStoreTests {
    func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-holidays-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    let sample = "BEGIN:VEVENT\nDTSTART;VALUE=DATE:20270101\nSUMMARY;LANGUAGE=zh_CN:元旦（休）\nX-APPLE-SPECIAL-DAY:WORK-HOLIDAY\nEND:VEVENT\n"

    @Test func fetchesWhenMissingAndCaches() async {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        var calls = 0
        let s = HolidayStore(directory: dir, fetch: { calls += 1; return Data(self.sample.utf8) })
        await s.refreshIfNeeded(now: Date())
        #expect(calls == 1)
        #expect(s.events.map(\.name) == ["元旦"])
        // 再来一次（新的实例读缓存），7 天内不联网
        let s2 = HolidayStore(directory: dir, fetch: { calls += 1; return Data() })
        #expect(s2.events.map(\.name) == ["元旦"])
        await s2.refreshIfNeeded(now: Date())
        #expect(calls == 1)
    }

    @Test func keepsCacheWhenFetchFails() async {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let s = HolidayStore(directory: dir, fetch: { Data(self.sample.utf8) })
        await s.refreshIfNeeded(now: Date())
        let s2 = HolidayStore(directory: dir, fetch: { throw URLError(.timedOut) })
        await s2.refreshIfNeeded(now: Date().addingTimeInterval(8 * 86400))
        #expect(s2.events.map(\.name) == ["元旦"])
    }
}
