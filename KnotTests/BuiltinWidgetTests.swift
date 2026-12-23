import Testing
import Foundation
@testable import Knot

struct WidgetLayoutTests {
    let sys = BuiltinWidget.system.id, wx = BuiltinWidget.weather.id, cal = BuiltinWidget.calendar.id

    /// 新用户、没有插件：系统 + 日历（日历卡里带天气，天气卡不单独放）
    @Test func defaultForNewUser() {
        let r = WidgetLayout.resolve(saved: nil, known: [], plugins: [])
        #expect(r.layout == [sys, cal])
        #expect(!r.layout.contains(wx))
    }

    /// 天气卡已经并进日历卡：不再能单独添加；放在首页的老用户自动去掉
    @Test func weatherCardRetired() {
        #expect(!BuiltinWidget.selectable.contains(.weather))
        #expect(BuiltinWidget.selectable.contains(.calendar))
        let r = WidgetLayout.resolve(saved: [sys, wx, cal], known: [], plugins: [])
        #expect(r.layout == [sys, cal])
    }

    /// 老用户已经有插件：保持现在的样子（系统 + 插件），内置的自己去设置里加
    @Test func existingUserKeepsPlugins() {
        let r = WidgetLayout.resolve(saved: nil, known: [], plugins: ["a.5m.py", "b.1h.sh"])
        #expect(r.layout == [sys, "a.5m.py", "b.1h.sh"])
        #expect(r.known == ["a.5m.py", "b.1h.sh"])
    }

    /// 新放进文件夹的脚本自动加到最后；移除过的不再回来
    @Test func newPluginAppendedRemovedStaysRemoved() {
        let r = WidgetLayout.resolve(saved: [sys, "a.5m.py"], known: ["a.5m.py", "old.sh"], plugins: ["a.5m.py", "old.sh", "c.1m.sh"])
        #expect(r.layout == [sys, "a.5m.py", "c.1m.sh"])
        #expect(r.known == ["a.5m.py", "old.sh", "c.1m.sh"])
    }
}

struct WeatherWidgetTests {
    /// 时区猜城市：中国大陆全用 Asia/Shanghai，猜不出在哪个城市，不猜
    @Test func defaultCityFromTimeZone() {
        #expect(WeatherWidget.defaultCity(TimeZone(identifier: "Asia/Shanghai")!) == "")
        #expect(WeatherWidget.defaultCity(TimeZone(identifier: "Asia/Tokyo")!) == "Tokyo")
        #expect(WeatherWidget.defaultCity(TimeZone(identifier: "America/New_York")!) == "New York")
        #expect(WeatherWidget.defaultCity(TimeZone(identifier: "GMT")!) == "")
    }

    @Test func weatherCodes() {
        #expect(WeatherWidget.describe(0).text == "晴")
        #expect(WeatherWidget.describe(2).icon == "cloud.sun.fill")
        #expect(WeatherWidget.describe(63).text == "中雨")
        #expect(WeatherWidget.describe(95).icon == "cloud.bolt.rain.fill")
    }

    private func fixture() -> Data {
        let hours = (0..<48).map { h in String(format: "\"2026-12-%02dT%02d:00\"", 14 + h / 24, h % 24) }.joined(separator: ",")
        let temps = (0..<48).map { String(Double($0) / 2) }.joined(separator: ",")
        let days = (0..<7).map { "\"2026-12-\(14 + $0)\"" }.joined(separator: ",")
        return Data("""
        {"current":{"time":"2026-12-14T21:00","temperature_2m":12.3,"apparent_temperature":10.1,"weather_code":2},
         "hourly":{"time":[\(hours)],"temperature_2m":[\(temps)]},
         "daily":{"time":[\(days)],"weather_code":[2,61,0,0,3,71,95],
                  "temperature_2m_max":[15.2,14,13,12,11,10,9],"temperature_2m_min":[8.1,7,6,5,4,3,2],
                  "precipitation_probability_max":[10,80,0,0,20,60,90]}}
        """.utf8)
    }

    @Test func outputPages() throws {
        let out = try WeatherWidget.output(from: fixture(), city: "上海")
        #expect(out.title == "天气")
        #expect(out.pages[0].stat?.text == "12°")
        #expect(out.pages[0].stat?.subtitle == "多云 · 体感 10° · 8°~15°")
        #expect(out.pages[0].value == "上海")
        #expect(out.pages[0].icon == "cloud.sun.fill")
        // 第二页：从现在起 24 小时
        let pts = try #require(out.pages[1].chart?.points)
        #expect(pts.count == 24)
        #expect(pts[0].label == "21时" && pts[0].value == 10.5)
        // 详情：7 天
        let items = try #require(out.detail?.items)
        #expect(items.count == 7)
        #expect(items[0].title == "12-14" && items[0].subtitle == "周一" && items[0].badge == "今天")
        #expect(items[0].value == "8°~15°")
        #expect(items[1].badge == "明天" && items[1].note == "小雨")
    }

    /// 日历卡要用的天气摘要：现在的温度、天气、图标、今天的最低～最高、城市；每天（按 12-14 这样的日期）的图标和最低～最高
    @Test func summaryForCalendarCard() throws {
        let out = try WeatherWidget.output(from: fixture(), city: "上海")
        let w = try #require(WeatherSummary(out))
        #expect(w.temp == "12°" && w.text == "多云" && w.icon == "cloud.sun.fill" && w.range == "8°~15°" && w.city == "上海")
        #expect(w.days["12-15"]?.icon == "cloud.rain.fill")
        #expect(w.days["12-15"]?.range == "7°~14°")
        #expect(WeatherSummary(PluginOutput(title: "天气", pages: [])) == nil)
    }
}

struct CalendarWidgetTests {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }()
    func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))! }
    func ev(_ t: String, _ s: Date, _ e: Date, allDay: Bool = false) -> CalEvent {
        CalEvent(title: t, start: s, end: e, allDay: allDay, calendar: "工作", color: "#3B82F6")
    }

    @Test func todayUpcoming() throws {
        let events = [ev("早会", at(14, 9), at(14, 9, 30)), ev("评审", at(14, 14), at(14, 15)),
                      ev("假期", at(14, 0), at(15, 0), allDay: true), ev("周会", at(15, 9, 30), at(15, 10))]
        let out = CalendarWidget.output(events: events, now: at(14, 10), calendar: cal)
        #expect(out.title == "日历")
        #expect(out.pages[0].value == "今天 3 项")
        let rows = try #require(out.pages[0].rows)
        #expect(rows.map(\.label) == ["假期", "评审"])          // 已经结束的早会不显示；全天的排前面
        #expect(rows.map(\.value) == ["全天", "14:00"])
        let items = try #require(out.detail?.items)
        #expect(items.count == 7)
        #expect(items[0].badge == "今天" && items[0].value == "3 项")
        #expect(items[1].badge == "明天" && items[1].table?.rows == [["09:30", "周会", "工作"]])
    }

    @Test func nothingLeftToday() {
        let out = CalendarWidget.output(events: [ev("周会", at(15, 9, 30), at(15, 10))], now: at(14, 10), calendar: cal)
        #expect(out.pages[0].stat?.text == "今天没日程")
        #expect(out.pages[0].stat?.subtitle == "明天 1 项 · 09:30 周会")
    }

    /// 详情里每天带农历和节日，放假 / 调休上班的日子标「休」「班」（今天、明天照旧标今天、明天）
    @Test func detailHasLunarAndHolidays() throws {
        let hol = [Holidays.Event(name: "冬至", start: cal.startOfDay(for: at(22, 0)), end: cal.startOfDay(for: at(23, 0)), kind: .festival),
                   Holidays.Event(name: "调休", start: cal.startOfDay(for: at(20, 0)), end: cal.startOfDay(for: at(21, 0)), kind: .work)]
        let out = CalendarWidget.output(events: [], holidays: hol, now: at(19, 10), calendar: cal)
        let items = try #require(out.detail?.items)
        #expect(items[0].subtitle == "周六 · 冬月十一")
        #expect(items[1].badge == "明天")
        #expect(items[3].subtitle == "周二 · 冬月十四 · 冬至")
        #expect(items[1].note == "调休上班 · 没有日程")
    }

    /// 详情里每天带上天气：列表右边换成当天最低～最高，右边先是天气、最高、最低、降水概率（今天多一个现在的温度），再是日程
    @Test func detailWithWeather() throws {
        let days = (0..<7).map { "\"2026-12-\(14 + $0)\"" }.joined(separator: ",")
        let hours = (0..<48).map { h in String(format: "\"2026-12-%02dT%02d:00\"", 14 + h / 24, h % 24) }.joined(separator: ",")
        let temps = (0..<48).map { String(Double($0) / 2) }.joined(separator: ",")
        let json = """
        {"current":{"time":"2026-12-14T21:00","temperature_2m":12.3,"apparent_temperature":10.1,"weather_code":2},
         "hourly":{"time":[\(hours)],"temperature_2m":[\(temps)]},
         "daily":{"time":[\(days)],"weather_code":[2,61,0,0,3,71,95],
                  "temperature_2m_max":[15.2,14,13,12,11,10,9],"temperature_2m_min":[8.1,7,6,5,4,3,2],
                  "precipitation_probability_max":[10,80,0,0,20,60,90]}}
        """
        let weather = try WeatherWidget.output(from: Data(json.utf8), city: "深圳")
        let cal0 = CalendarWidget.output(events: [ev("周会", at(15, 9, 30), at(15, 10))], now: at(14, 10), calendar: cal)
        let merged = CalendarWidget.withWeather(cal0, weather: weather)
        let items = try #require(merged.detail?.items)
        #expect(items[0].value == "8°~15°")
        #expect(items[0].stats?.map(\.title) == ["现在", "天气", "最高", "最低", "降水概率"])
        #expect(items[0].stats?.first?.value == "12°")
        #expect(items[1].stats?.map(\.title) == ["天气", "最高", "最低", "降水概率"])
        #expect(items[1].stats?[0].value == "小雨")
        #expect(items[1].table?.rows == [["09:30", "周会", "工作"]])          // 日程照旧
        #expect(merged.pages == cal0.pages)                                   // 卡片本身不变
        #expect(CalendarWidget.withWeather(cal0, weather: nil) == cal0)
    }

    @Test func noPermissionLinksToSettings() {
        let out = CalendarWidget.permissionOutput
        #expect(out.open?.absoluteString.hasPrefix("x-apple.systempreferences:") == true)
    }
}

/// 记录内置卡被加载的次数和配置
final class FakeBuiltinLoader: @unchecked Sendable {
    /// 天气和日历会同时来取，要加锁，不然偶尔丢一条
    private let lock = NSLock()
    private var log: [String] = []
    var calls: [String] { lock.withLock { log } }
    func load(_ k: BuiltinWidget, _ cfg: String) async throws -> PluginOutput {
        lock.withLock { log.append("\(k.rawValue):\(cfg)") }
        return PluginOutput(title: k.title, pages: [.init(title: k.title, icon: nil, tint: nil, value: cfg, chart: nil,
                                                          stat: .init(text: "1", subtitle: nil), rows: nil)])
    }
}

@MainActor
struct WidgetStoreLayoutTests {
    private func settings() -> AppSettings { AppSettings(defaults: UserDefaults(suiteName: "knot-wl-\(UUID().uuidString)")!) }
    private func folder(_ names: [String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-wl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for n in names { try "echo".write(to: dir.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        return dir
    }
    private func settle(_ s: WidgetDataStore) async {
        for _ in 0..<50 where (s.plugins + s.builtins).contains(where: \.loading) { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// 新用户：默认三张卡，天气和日历都取一次；改城市只重取天气
    @Test func defaultBuiltinsAndCityChange() async throws {
        let st = settings(); st.weatherCity = "Shanghai"
        let fake = FakeBuiltinLoader()
        let store = WidgetDataStore(folder: try folder([]), runner: FakeRunner().run, builtinLoader: fake.load)
        store.settings = st
        store.refreshPlugins(now: Date()); await settle(store)
        // 新用户首页：系统 + 日历（日历卡里带天气），天气不单独占一张卡，但数据照样取（日历卡要用）
        #expect(WidgetLayout.defaultLayout == [BuiltinWidget.system.id, BuiltinWidget.calendar.id])
        #expect(store.visibleIDs == WidgetLayout.defaultLayout)
        #expect(st.widgetLayout == WidgetLayout.defaultLayout)
        #expect(Set(fake.calls) == ["weather:Shanghai", "calendar:"])
        st.weatherCity = "Tokyo"
        store.refreshPlugins(now: Date()); await settle(store)
        #expect(fake.calls.filter { $0.hasPrefix("weather") } == ["weather:Shanghai", "weather:Tokyo"])
        #expect(fake.calls.filter { $0.hasPrefix("calendar") }.count == 1)
        #expect(store.plugin(BuiltinWidget.weather.id)?.output?.pages.first?.value == "Tokyo")
    }

    /// 在设置里移除的插件不跑、不显示
    @Test func removedPluginNotRun() async throws {
        let st = settings()
        st.widgetLayout = [BuiltinWidget.system.id]
        st.knownPlugins = ["a.5m.sh"]
        let runner = FakeRunner()
        let store = WidgetDataStore(folder: try folder(["a.5m.sh"]), runner: runner.run, builtinLoader: FakeBuiltinLoader().load)
        store.settings = st
        store.refreshPlugins(now: Date()); await settle(store)
        #expect(runner.calls.isEmpty)
        #expect(store.visibleIDs == [BuiltinWidget.system.id])
    }
}

@MainActor
struct WidgetMaxVisibleTests {
    /// 全是小卡时首页最多 8 张，按设置里的顺序取前 8 张；第 9 张不显示也不去跑
    @Test func onlyFirstEightShown() async throws {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-max-\(UUID().uuidString)")!)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-max-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let names = (1...8).map { "p\($0).5m.sh" }
        for n in names { try "echo".write(to: dir.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        st.widgetLayout = [BuiltinWidget.system.id] + names
        st.knownPlugins = names
        for id in st.widgetLayout! { st.setWidgetSize(.small, for: id) }   // 全是小卡：8 格放 8 张
        let runner = FakeRunner()
        let store = WidgetDataStore(folder: dir, runner: runner.run, builtinLoader: FakeBuiltinLoader().load)
        store.settings = st
        store.refreshPlugins(now: Date())
        for _ in 0..<100 where Set(runner.calls).count < 7 { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(store.visibleIDs == [BuiltinWidget.system.id] + names.prefix(7))
        #expect(Set(runner.calls) == Set(names.prefix(7)))
    }
}

/// 天气城市：留空 = 自动定位；定位不到时，中国大陆以外按时区猜，中国大陆提示去开定位或填城市
struct WeatherPlaceTests {
    let sz = WeatherWidget.Place(name: "深圳", latitude: 22.5, longitude: 114.1)

    @Test func emptyCityUsesLocation() async throws {
        var asked: [String] = []
        let p = try await WeatherWidget.place(for: "", tz: TimeZone(identifier: "Asia/Shanghai")!,
                                              locate: { self.sz }, geocode: { asked.append($0); return self.sz })
        #expect(p == sz && asked.isEmpty)
    }

    @Test func noLocationOutsideChinaGuessesFromTimeZone() async throws {
        var asked: [String] = []
        _ = try await WeatherWidget.place(for: "", tz: TimeZone(identifier: "America/New_York")!,
                                          locate: { nil }, geocode: { asked.append($0); return self.sz })
        #expect(asked == ["New York"])
    }

    @Test func noLocationInChinaAsksToFix() async {
        await #expect(throws: WidgetError.self) {
            _ = try await WeatherWidget.place(for: "", tz: TimeZone(identifier: "Asia/Shanghai")!, locate: { nil }, geocode: { _ in self.sz })
        }
    }

    @Test func typedCityWins() async throws {
        var located = false
        var asked: [String] = []
        _ = try await WeatherWidget.place(for: " 深圳 ", tz: .current, locate: { located = true; return nil }, geocode: { asked.append($0); return self.sz })
        #expect(asked == ["深圳"] && !located)
    }
}

/// 以前按时区猜出来存下的城市（比如中国大陆都被猜成 Shanghai）改回自动定位；自己填的保留
@MainActor
struct WeatherCitySettingTests {
    func defaults() -> UserDefaults { UserDefaults(suiteName: "knot-city-\(UUID().uuidString)")! }

    @Test func newUserIsAuto() {
        #expect(AppSettings(defaults: defaults()).weatherCity == "")
    }

    @Test func oldGuessBecomesAuto() {
        let d = defaults()
        d.set("Shanghai", forKey: "weatherCity")
        #expect(AppSettings(defaults: d, timeZone: TimeZone(identifier: "Asia/Shanghai")!).weatherCity == "")
        let d2 = defaults()
        d2.set("深圳", forKey: "weatherCity")
        #expect(AppSettings(defaults: d2, timeZone: TimeZone(identifier: "Asia/Shanghai")!).weatherCity == "深圳")
    }
}

/// 钉在桌面上的天气卡也去掉（天气并进日历卡了）
@MainActor
struct PinnedWeatherRetiredTests {
    @Test func dropsPinnedWeather() throws {
        let d = UserDefaults(suiteName: "knot-pin-\(UUID().uuidString)")!
        let pins = [PinnedWidget(id: BuiltinWidget.weather.id, x: 0, y: 0, onTop: false), PinnedWidget(id: BuiltinWidget.calendar.id, x: 0, y: 0, onTop: false)]
        d.set(try JSONEncoder().encode(pins), forKey: "pinnedWidgets")
        #expect(AppSettings(defaults: d).pinnedWidgets.map(\.id) == [BuiltinWidget.calendar.id])
    }
}

/// 启动器底栏：Knot 自己占多少内存
struct KnotMemoryTextTests {
    @Test func formats() {
        #expect(MemoryStats.text(mb: 32) == "32 MB")
        #expect(MemoryStats.text(mb: 1024) == "1 GB")
        #expect(MemoryStats.text(mb: 1300) == "1.3 GB")
        #expect(MemoryStats.text(mb: 0) == nil)
    }
}
