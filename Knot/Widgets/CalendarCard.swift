import AppKit
import SwiftUI

/// 日历卡（带天气）：今天几号、星期几、农历和节日，现在的天气和今天的最低～最高；下一个假期还有几天、放几天，最近的调休上班日；
/// 有日历权限再列今天的日程。节假日来自苹果的节假日日历（HolidayStore），不要日历权限也能用；天气来自天气卡的数据（没放天气卡也会取）
struct CalendarCard: View {
    let state: PluginState?
    let weather: PluginState?
    @ObservedObject var holidays: HolidayStore
    @Environment(\.widgetFit) private var fit

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date
            Card(title: BuiltinWidget.calendar.title, icon: BuiltinWidget.calendar.icon, tint: .red,
                 trailing: summary?.city ?? "", error: state?.output == nil ? nil : state?.error) {
                if fit.wide {
                    HStack(alignment: .top, spacing: 18) {
                        dateBlock(now, year: true).frame(width: UIScale.s(fit.tall ? 150 : 128), alignment: .leading)
                        VStack(alignment: .leading, spacing: 8) {
                            weatherRow(large: true)
                            holidayLines(now, workdays: fit.tall ? 2 : 1)
                            events(max: fit.tall ? 4 : 2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if fit.tall {
                        Spacer(minLength: 0)
                        // 宽而高的卡片放两周
                        weekStrip(now, from: 0)
                        weekStrip(now, from: 7)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        dateBlock(now, year: fit.tall)
                        weatherRow(large: false)
                        Spacer(minLength: 0)
                        if fit.tall {
                            events(max: 3)
                            Spacer(minLength: 0)
                        } else {
                            nextEvent
                        }
                        holidayLines(now, workdays: 1)
                        if fit.tall { weekStrip(now, from: 0) }
                    }
                }
            }
        }
        .task {
            // 钉在桌面上的卡一直开着，隔几小时看一次要不要更新
            while !Task.isCancelled {
                await holidays.refreshIfNeeded()
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }

    private var page: PluginOutput.Page? { state?.output?.pages.first }
    private var summary: WeatherSummary? { weather?.output.flatMap(WeatherSummary.init) }

    // MARK: 天气

    /// 图标 + 温度 + 天气和今天的最低～最高；还没取到时不占地方，取失败写一行原因
    @ViewBuilder
    private func weatherRow(large: Bool) -> some View {
        if let w = summary {
            HStack(spacing: 8) {
                Image(systemName: w.icon).symbolRenderingMode(.multicolor).font(.ks(size: large ? 22 : 17))
                Text(w.temp).font(.ks(size: large ? 22 : 17, weight: .semibold, design: .rounded))
                VStack(alignment: .leading, spacing: 0) {
                    Text(w.text).font(.ks(size: 10.5, weight: .medium))
                    Text(w.range).font(.ks(size: 10)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        } else if let e = weather?.error {
            Label(e, systemImage: "cloud").font(.ks(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1)
        }
    }

    // MARK: 日期

    private func dateBlock(_ now: Date, year: Bool) -> some View {
        let cal = Calendar.current
        let festivals = Holidays.festivals(holidays.events, on: now)
        return HStack(alignment: .center, spacing: 10) {
            Text("\(cal.component(.day, from: now))")
                .font(.ks(size: fit.tall ? 46 : 36, weight: .semibold, design: .rounded))
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(cal.component(.month, from: now)) 月 · \(DayText.weekday(now, cal))")
                    .font(.ks(size: 12, weight: .medium))
                Text(Lunar.text(now)).font(.ks(size: 11)).foregroundStyle(.secondary)
                // 干支年（小卡片不放）；今天有节日、节气的话跟在后面
                if year || !festivals.isEmpty {
                    (Text(year ? Lunar.year(now) : "").foregroundStyle(.tertiary)
                     + Text(festivals.isEmpty ? "" : (year ? " · " : "") + festivals.joined(separator: " · ")).foregroundStyle(.orange))
                        .font(.ks(size: 11))
                }
            }
            .lineLimit(1)
        }
    }

    // MARK: 假期、调休

    @ViewBuilder
    private func holidayLines(_ now: Date, workdays n: Int) -> some View {
        let es = holidays.events
        VStack(alignment: .leading, spacing: 5) {
            if let h = Holidays.nextHoliday(es, now: now) {
                line("flag.fill", .orange, Holidays.holidayText(h))
            }
            ForEach(Array(Holidays.workdays(es, now: now, within: 14).prefix(n).enumerated()), id: \.offset) { _, d in
                line("briefcase.fill", .blue, Holidays.workdayText(d, now: now))
            }
        }
    }

    private func line(_ icon: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.ks(size: 10)).foregroundStyle(color).frame(width: UIScale.s(14))
            Text(text).font(.ks(size: 11.5)).lineLimit(1).minimumScaleFactor(0.85)
        }
    }

    // MARK: 这周 7 天

    /// 从今天往后第 from 天起的 7 天：星期、日期、农历（初一显示月份、有节日显示节日），放假标「休」、调休上班标「班」
    private func weekStrip(_ now: Date, from start: Int) -> some View {
        let cal = Calendar.current
        let es = holidays.events
        return HStack(spacing: 0) {
            ForEach(start..<start + 7, id: \.self) { k in
                let d = cal.date(byAdding: .day, value: k, to: now)!
                let mark = Holidays.mark(es, on: d)
                let fest = Holidays.festivals(es, on: d).first
                let lunar = Lunar.text(d)
                let lunarDay = lunar.hasSuffix("初一") ? String(lunar.dropLast(2)) : String(lunar.suffix(2))
                VStack(spacing: 2) {
                    if start == 0 {
                        Text(DayText.weekday(d, cal).replacingOccurrences(of: "周", with: "")).font(.ks(size: 9.5)).foregroundStyle(.tertiary)
                    }
                    Text("\(cal.component(.day, from: d))")
                        .font(.ks(size: 13, weight: k == 0 ? .bold : .medium, design: .rounded))
                        .foregroundStyle(k == 0 ? Color.white : mark == .off ? .green : mark == .work ? .red : .primary)
                        .frame(width: UIScale.s(24), height: UIScale.s(24))
                        .background(Circle().fill(k == 0 ? Color.red : .clear))
                    Text(fest ?? lunarDay).font(.ks(size: 9)).foregroundStyle(fest == nil ? .secondary : Color.orange).lineLimit(1).minimumScaleFactor(0.7)
                    // 天气预报只有 7 天
                    if let day = summary?.days[DayText.md(d, cal)] {
                        Image(systemName: day.icon).symbolRenderingMode(.multicolor).font(.ks(size: 11)).help(day.range)
                    } else if summary != nil {
                        Text(" ").font(.ks(size: 11))
                    }
                    Text(mark == .off ? String(localized: "休") : mark == .work ? String(localized: "班") : " ")
                        .font(.ks(size: 9, weight: .semibold)).foregroundStyle(mark == .off ? .green : .red)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// 小卡片：只放下一个日程（一行）
    @ViewBuilder
    private var nextEvent: some View {
        if state?.output?.open == nil, let r = page?.rows?.first {
            HStack(spacing: 6) {
                Capsule().fill(PluginColor.parse(r.tint) ?? .red).frame(width: 3, height: 12)
                Text(r.label).font(.ks(size: 11.5)).lineLimit(1)
                Spacer(minLength: 4)
                Text(r.value).font(.ks(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 日程（有日历权限才有）

    @ViewBuilder
    private func events(max n: Int) -> some View {
        if state?.output?.open != nil {
            // 没给日历权限：一行去开，不占大地方
            Button {
                if let url = state?.output?.open { NSWorkspace.shared.open(url) }
            } label: {
                Label("开日历权限，这里显示日程", systemImage: "calendar.badge.plus").font(.ks(size: 11)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        } else if let rows = page?.rows, !rows.isEmpty {
            Divider().opacity(0.5)
            ForEach(Array(rows.prefix(n).enumerated()), id: \.offset) { _, r in
                HStack(spacing: 6) {
                    Capsule().fill(PluginColor.parse(r.tint) ?? .red).frame(width: 3, height: 12)
                    Text(r.label).font(.ks(size: 11.5)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(r.value).font(.ks(size: 11)).foregroundStyle(.secondary)
                }
            }
        } else if let st = page?.stat {
            Divider().opacity(0.5)
            Text(st.subtitle.map { "\(st.text) · \($0)" } ?? st.text).font(.ks(size: 11)).foregroundStyle(.secondary).lineLimit(2)
        }
    }
}
