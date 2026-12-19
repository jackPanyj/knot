import Foundation

/// App 自带的小组件（不用写脚本）。插件文件夹里的脚本是另一种来源
enum BuiltinWidget: String, CaseIterable, Sendable {
    case system, weather, calendar, aiQuota, pomodoro

    var id: String { "builtin." + rawValue }

    /// 设置里能加到首页的。天气卡已经并进日历卡，只留着给日历卡取天气数据，不能单独加了
    static let selectable = allCases.filter { $0 != .weather }
    init?(id: String) {
        guard id.hasPrefix("builtin."), let k = BuiltinWidget(rawValue: String(id.dropFirst(8))) else { return nil }
        self = k
    }

    var title: String {
        switch self {
        case .system: String(localized: "系统")
        case .weather: String(localized: "天气")
        case .calendar: String(localized: "日历")
        case .aiQuota: String(localized: "AI 额度")
        case .pomodoro: String(localized: "番茄钟")
        }
    }

    var icon: String {
        switch self {
        case .system: "gauge.with.dots.needle.33percent"
        case .weather: "cloud.sun.fill"
        case .calendar: "calendar"
        case .aiQuota: "gauge.with.needle"
        case .pomodoro: "timer"
        }
    }

    var summary: String {
        switch self {
        case .system: String(localized: "磁盘、内存、CPU")
        case .weather: String(localized: "当前天气、24 小时气温、7 天预报（Open-Meteo，免费）")
        case .calendar: String(localized: "今天几号、农历、天气、下一个假期和调休上班日；给了日历权限再显示日程")
        case .aiQuota: String(localized: "Claude Code、Codex 订阅的 5 小时和每周额度用了多少（读本机登录，不上传）")
        case .pomodoro: String(localized: "专注 25 分钟、休息 5 分钟；卡片上直接开始、暂停，菜单栏显示倒计时")
        }
    }

    /// 多久刷新一次（系统卡是实时的）
    var interval: TimeInterval {
        switch self {
        case .system: 2
        case .weather: 1800
        case .calendar: 300
        case .aiQuota: 300
        case .pomodoro: 86400   // 自己每秒走，不走刷新
        }
    }
}

/// 启动器首页显示哪些卡、按什么顺序
enum WidgetLayout {
    /// 日历卡里带了天气，所以新用户默认不单独放天气卡
    static let defaultLayout = [BuiltinWidget.system.id, BuiltinWidget.calendar.id]

    /// saved：存过的顺序（nil = 还没设过）；known：见过的插件（移除过的不会自动回来）；plugins：文件夹里现在的脚本
    /// autoAdd：第一次见到就自动放上首页的内置卡（比如装了 Claude Code／Codex 的「AI 额度」）；记进 known，用户移除后不再加回来
    static func resolve(saved: [String]?, known: [String], plugins: [String], autoAdd: [String] = []) -> (layout: [String], known: [String]) {
        var known = known
        guard var layout = saved?.filter({ $0 != BuiltinWidget.weather.id }) else {
            // 第一次：已经有插件的老用户保持原样，新用户给默认三张
            let layout = (plugins.isEmpty ? defaultLayout : [BuiltinWidget.system.id] + plugins) + autoAdd
            return (layout, plugins + autoAdd)
        }
        for a in autoAdd where !known.contains(a) {
            known.append(a)
            if !layout.contains(a) { layout.append(a) }
        }
        for p in plugins where !known.contains(p) {
            known.append(p)
            if !layout.contains(p) { layout.append(p) }
        }
        return (layout, known)
    }
}

extension PluginOutput {
    init(title: String, icon: String? = nil, tint: String? = nil, pages: [Page], detail: Detail? = nil, open: URL? = nil) {
        self.title = title; self.icon = icon; self.tint = tint; self.pages = pages; self.detail = detail; self.open = open
    }
}

enum DayText {
    static func md(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.month, .day], from: d)
        return String(format: "%02d-%02d", c.month ?? 0, c.day ?? 0)
    }
    static func weekday(_ d: Date, _ cal: Calendar) -> String {
        [String(localized: "周日"), String(localized: "周一"), String(localized: "周二"), String(localized: "周三"), String(localized: "周四"), String(localized: "周五"), String(localized: "周六")][cal.component(.weekday, from: d) - 1]
    }
    static func badge(_ d: Date, now: Date, _ cal: Calendar) -> String? {
        cal.isDate(d, inSameDayAs: now) ? String(localized: "今天") : cal.isDate(d, inSameDayAs: cal.date(byAdding: .day, value: 1, to: now)!) ? String(localized: "明天") : nil
    }
    static func hm(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
