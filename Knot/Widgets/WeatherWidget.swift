import Foundation

/// 天气卡：Open-Meteo（免费、不用 key）。城市在设置里填，默认按系统时区猜
enum WeatherWidget {
    /// 定位不到时按时区猜城市："Asia/Tokyo" → "Tokyo"；GMT 这类没有城市的返回空。
    /// 中国大陆全用 Asia/Shanghai，猜不出是哪个城市（深圳的人会被猜成上海），也返回空
    static func defaultCity(_ tz: TimeZone = .current) -> String {
        if ["Asia/Shanghai", "Asia/Chongqing", "Asia/Harbin", "Asia/Urumqi", "PRC"].contains(tz.identifier) { return "" }
        return oldGuess(tz)
    }

    /// 以前的猜法（存下来的城市如果正好等于它，说明不是用户自己填的）
    static func oldGuess(_ tz: TimeZone) -> String {
        let parts = tz.identifier.split(separator: "/")
        guard parts.count >= 2, let last = parts.last, !["UTC", "GMT"].contains(String(parts[0])), parts[0] != "Etc" else { return "" }
        return last.replacingOccurrences(of: "_", with: " ")
    }

    static func describe(_ code: Int) -> (text: String, icon: String) {
        switch code {
        case 0: (String(localized: "晴"), "sun.max.fill")
        case 1: (String(localized: "大部晴朗"), "sun.max.fill")
        case 2: (String(localized: "多云"), "cloud.sun.fill")
        case 3: (String(localized: "阴"), "cloud.fill")
        case 45, 48: (String(localized: "雾"), "cloud.fog.fill")
        case 51, 53, 55, 56, 57: (String(localized: "毛毛雨"), "cloud.drizzle.fill")
        case 61, 66: (String(localized: "小雨"), "cloud.rain.fill")
        case 63: (String(localized: "中雨"), "cloud.rain.fill")
        case 65, 67: (String(localized: "大雨"), "cloud.heavyrain.fill")
        case 80, 81, 82: (String(localized: "阵雨"), "cloud.sun.rain.fill")
        case 71, 77, 85: (String(localized: "小雪"), "cloud.snow.fill")
        case 73, 75, 86: (String(localized: "大雪"), "cloud.snow.fill")
        case 95, 96, 99: (String(localized: "雷阵雨"), "cloud.bolt.rain.fill")
        default: ("—", "cloud.fill")
        }
    }

    private struct Forecast: Decodable {
        struct Current: Decodable { var time: String; var temperature_2m: Double; var apparent_temperature: Double; var weather_code: Int }
        struct Hourly: Decodable { var time: [String]; var temperature_2m: [Double?] }
        struct Daily: Decodable {
            var time: [String]; var weather_code: [Int?]
            var temperature_2m_max: [Double?]; var temperature_2m_min: [Double?]
            var precipitation_probability_max: [Double?]?
        }
        var current: Current; var hourly: Hourly; var daily: Daily
    }

    private static func deg(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))°" } ?? "—" }

    /// 时间都按 timezone=auto 返回的当地时间字符串处理，不涉及本机时区
    static func output(from data: Data, city: String) throws -> PluginOutput {
        let f = try JSONDecoder().decode(Forecast.self, from: data)
        let now = describe(f.current.weather_code)
        let today = f.daily
        let range = "\(deg(today.temperature_2m_min.first ?? nil).dropLast())°~\(deg(today.temperature_2m_max.first ?? nil))"
        let page1 = PluginOutput.Page(title: String(localized: "天气"), icon: now.icon, tint: "orange", value: city, chart: nil,
                                      stat: .init(text: deg(f.current.temperature_2m),
                                                  subtitle: String(localized: "\(now.text) · 体感 \(deg(f.current.apparent_temperature)) · \(range)")),
                                      rows: nil)
        // 从当前这个小时起 24 小时
        let hourKey = String(f.current.time.prefix(13))
        let start = f.hourly.time.firstIndex { $0.hasPrefix(hourKey) } ?? 0
        let points: [PluginOutput.Point] = f.hourly.time.indices.dropFirst(start).prefix(24).compactMap { i in
            guard let t = f.hourly.temperature_2m[i] else { return nil }
            let h = Int(f.hourly.time[i].dropFirst(11).prefix(2)) ?? 0
            return .init(label: String(localized: "\(h)时"), value: t, display: deg(t))
        }
        let page2 = PluginOutput.Page(title: String(localized: "24 小时"), icon: "thermometer.medium", tint: "orange", value: city,
                                      chart: .init(points: points, average: false, averageText: nil, unit: nil, unitSuffix: "°"),
                                      stat: nil, rows: nil)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let parse: (String) -> Date? = { s in
            let p = s.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
        }
        let first = parse(today.time.first ?? "")
        let items: [PluginOutput.DetailItem] = today.time.indices.compactMap { i in
            guard let d = parse(today.time[i]) else { return nil }
            let w = describe(today.weather_code[i] ?? -1)
            let lo = today.temperature_2m_min[i], hi = today.temperature_2m_max[i]
            let rain = today.precipitation_probability_max?[i] ?? nil
            return .init(title: DayText.md(d, cal), subtitle: DayText.weekday(d, cal),
                         badge: first.flatMap { DayText.badge(d, now: $0, cal) }, warning: nil,
                         value: "\(deg(lo).dropLast())°~\(deg(hi))", tint: nil,
                         stats: [.init(title: String(localized: "最高"), value: deg(hi), sub: nil), .init(title: String(localized: "最低"), value: deg(lo), sub: nil),
                                 .init(title: String(localized: "降水概率"), value: rain.map { "\(Int($0))%" } ?? "—", sub: nil)],
                         table: nil, note: w.text)
        }
        return PluginOutput(title: String(localized: "天气"), icon: now.icon, tint: "orange", pages: [page1, page2], detail: .init(items: items))
    }

    /// 城市名 → 经纬度（结果记在内存里，改城市才重新查）
    struct Place: Decodable, Equatable, Sendable { var name: String; var latitude: Double; var longitude: Double }
    nonisolated(unsafe) private static var places: [String: Place] = [:]

    /// 第一次连接偶尔卡住（走代理时实测过 16 秒没响应，紧接着再请求 0.3 秒就回来）：8 秒没回就换个连接再试一次
    private static func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        for timeout in [8.0, 15.0] {
            do {
                return try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: timeout))
            } catch let e as URLError where e.code == .timedOut {
                continue
            }
        }
        throw WidgetError.message(String(localized: "天气服务超时，稍后会自动重试"))
    }

    /// 用哪里的天气：填了城市就查城市；没填就用定位；定位不到时，中国大陆以外按时区猜，中国大陆提示去开定位或填城市
    static func place(for city: String, tz: TimeZone = .current,
                      locate: () async -> Place?, geocode: (String) async throws -> Place) async throws -> Place {
        let city = city.trimmingCharacters(in: .whitespaces)
        if !city.isEmpty { return try await geocode(city) }
        if let p = await locate() { return p }
        let guess = defaultCity(tz)
        guard !guess.isEmpty else {
            throw WidgetError.message(String(localized: "没拿到位置：在 系统设置 → 隐私与安全性 → 定位服务 里打开 Knot，或在 设置 → 小组件 填城市"))
        }
        return try await geocode(guess)
    }

    /// 城市名 → 经纬度（结果记在内存里，改城市才重新查）
    static func geocode(_ city: String) async throws -> Place {
        if let p = places[city] { return p }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"), .init(name: "language", value: (Bundle.main.preferredLocalizations.first ?? "zh").hasPrefix("zh") ? "zh" : "en")]
        struct R: Decodable { var results: [Place]? }
        let (data, _) = try await fetch(c.url!)
        guard let p = try JSONDecoder().decode(R.self, from: data).results?.first else {
            throw WidgetError.message(String(localized: "找不到城市「\(city)」，换个写法试试（中英文都行）"))
        }
        places[city] = p
        return p
    }

    static func load(city: String) async throws -> PluginOutput {
        let place = try await place(for: city, locate: { await WeatherLocator.shared.locate() }, geocode: geocode)
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(place.latitude)), .init(name: "longitude", value: String(place.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code"),
            .init(name: "hourly", value: "temperature_2m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "7"),
        ]
        let (data, resp) = try await fetch(c.url!)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw WidgetError.message(String(localized: "天气服务暂时不可用")) }
        return try output(from: data, city: place.name)
    }
}

/// 日历卡里用的天气：从天气卡的输出里取现在的温度、天气、今天的最低～最高，以及每天的图标和温度
struct WeatherSummary: Equatable {
    struct Day: Equatable { var icon: String; var range: String }
    var temp: String
    var text: String
    var icon: String
    var range: String
    var city: String
    /// 按「12-14」这样的日期
    var days: [String: Day]

    init?(_ out: PluginOutput) {
        guard let p = out.pages.first, let st = p.stat else { return nil }
        let parts = (st.subtitle ?? "").components(separatedBy: " · ")
        temp = st.text
        text = parts.first ?? ""
        range = parts.count > 1 ? parts[parts.count - 1] : ""
        icon = p.icon ?? "cloud.fill"
        city = p.value ?? ""
        var d: [String: Day] = [:]
        for it in out.detail?.items ?? [] {
            d[it.title] = Day(icon: WeatherWidget.icon(forText: it.note ?? ""), range: it.value ?? "")
        }
        days = d
    }
}

extension WeatherWidget {
    /// 「小雨」→ 对应的图标（详情里只存了文字）
    static func icon(forText text: String) -> String {
        for code in [0, 1, 2, 3, 45, 51, 61, 63, 65, 80, 71, 73, 95] where describe(code).text == text { return describe(code).icon }
        return "cloud.fill"
    }
}
