import AppKit
import SwiftUI
import Charts

/// 启动器首页：4 列 × 2 排的格子，每张卡自选小 / 中 / 大，按设置里的顺序往里放（系统卡、天气 / 日历等内置卡、插件脚本），不到 4 张平分铺满
struct WidgetHome: View {
    @ObservedObject var store: WidgetDataStore
    var open: (LauncherRoute) -> Void
    var openSettings: () -> Void = {}
    var pin: (String) -> Void = { _ in }
    var unpin: (String) -> Void = { _ in }
    var isPinned: (String) -> Bool = { _ in false }

    var body: some View {
        let ids = store.visibleIDs
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("小组件").font(.ks(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button(action: openSettings) {
                    Label("自定义", systemImage: "slider.horizontal.3").font(.ks(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("在设置里添加、移除、排序卡片，或者写自己的插件")
            }
            .padding(.horizontal, 4)
            if ids.isEmpty {
                EmptyWidgetsCard(openSettings: openSettings)
            } else {
                // 4 列 × 2 排的格子，小 1 格、中横 2 格、大 2×2；只用到的行列铺满
                GeometryReader { geo in
                    let gap: CGFloat = 10
                    let g = store.grid
                    let cw = (geo.size.width - gap * CGFloat(max(g.cols - 1, 0))) / CGFloat(max(g.cols, 1))
                    let ch = (geo.size.height - gap * CGFloat(max(g.rows - 1, 0))) / CGFloat(max(g.rows, 1))
                    ZStack(alignment: .topLeading) {
                        ForEach(g.placements, id: \.id) { p in
                            let w = cw * CGFloat(p.w) + gap * CGFloat(p.w - 1)
                            let h = ch * CGFloat(p.h) + gap * CGFloat(p.h - 1)
                            card(p.id)
                                .frame(width: w, height: h)
                                .environment(\.widgetFit, WidgetFit(width: w, height: h, scale: UIScale.factor))
                                .offset(x: (cw + gap) * CGFloat(p.col), y: (ch + gap) * CGFloat(p.row))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func card(_ id: String) -> some View {
        WidgetCardView(store: store, id: id, open: open)
            .contextMenu {
                if isPinned(id) {
                    Button("取消钉住") { unpin(id) }
                } else {
                    Button("钉到桌面") { pin(id) }
                }
            }
    }
}

/// 一张小组件卡（首页和钉到桌面共用）
struct WidgetCardView: View {
    @ObservedObject var store: WidgetDataStore
    let id: String
    var open: (LauncherRoute) -> Void
    /// 钉住的窗口自己处理点击（要区分拖动和单击）
    var tappable = true

    /// 点卡片去哪：系统卡和有详情的插件进详情页
    static func route(for id: String, store: WidgetDataStore) -> LauncherRoute? {
        if id == BuiltinWidget.system.id { return .plugin(id: id, title: String(localized: "系统")) }
        if let out = store.plugin(id)?.output, out.detail?.items.isEmpty == false { return .plugin(id: id, title: out.title) }
        return nil
    }

    var body: some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                guard tappable else { return }
                if let r = Self.route(for: id, store: store) { open(r) }
                else if let url = store.plugin(id)?.output?.open { NSWorkspace.shared.open(url) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if id == BuiltinWidget.system.id {
            SystemCard(snapshot: store.system)
                .help(tappable ? String(localized: "点击看 CPU、内存占用排行") : "")
        } else if id == BuiltinWidget.aiQuota.id {
            AIQuotaCard(state: store.plugin(id))
        } else if id == BuiltinWidget.calendar.id {
            CalendarCard(state: store.plugin(id), weather: store.plugin(BuiltinWidget.weather.id), holidays: .shared)
        } else if id == BuiltinWidget.pomodoro.id {
            PomodoroCard(pomodoro: .shared)
        } else if let p = store.plugin(id) {
            PluginCard(state: p)
        } else {
            Color.clear
        }
    }
}

struct EmptyWidgetsCard: View {
    var openSettings: () -> Void
    var body: some View {
        Card(title: String(localized: "没有小组件"), icon: "square.grid.2x2.fill", tint: .gray) {
            VStack(alignment: .leading, spacing: 8) {
                Text("可以在设置里加回系统、天气、日历，或者往插件文件夹放一个脚本做自己的卡片。")
                    .font(.ks(size: 12)).foregroundStyle(.secondary)
                Button("打开小组件设置", action: openSettings).controlSize(.small)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 卡片外框：标题 + 右上角数值 + 出错小图标
struct Card<Content: View>: View {
    var title: String
    var icon: String
    var tint: Color
    var trailing: String = ""
    /// 标题旁的小标签（带奖杯图标）；有 badgeAction 时可以点
    var badge: String? = nil
    var badgeAction: (() -> Void)? = nil
    var badgeHelp: String? = nil
    var error: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.ks(size: 10, weight: .bold)).foregroundStyle(.white)
                    .frame(width: UIScale.s(18), height: UIScale.s(18)).background(RoundedRectangle(cornerRadius: 5).fill(tint.gradient))
                Text(title).font(.ks(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                if let badge {
                    let label = HStack(spacing: 3) {
                        Image(systemName: "trophy.fill").font(.ks(size: 9)).foregroundStyle(.yellow)
                        Text(badge).font(.ks(size: 11, weight: .medium)).monospacedDigit().lineLimit(1)
                        if badgeAction != nil { Image(systemName: "arrow.up.right").font(.ks(size: 8, weight: .semibold)) }
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .fixedSize()
                    if let badgeAction {
                        Button(action: badgeAction) { label }.buttonStyle(.plain).help(badgeHelp ?? "")
                    } else {
                        label
                    }
                }
                if let error {
                    Image(systemName: "exclamationmark.triangle.fill").font(.ks(size: 10)).foregroundStyle(.orange)
                        .help("刷新失败，显示的是上次的数据：\(error)")
                }
                Spacer(minLength: 4)
                Text(trailing).font(.ks(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.07), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// 系统卡：CPU（含 10 分钟走势）、内存（压力）、磁盘、电池、网速、最占 CPU 的 App。点开看排行
struct SystemCard: View {
    var snapshot: SystemSnapshot?
    @Environment(\.widgetFit) private var fit
    /// 矮卡片：去掉走势线和底部几行
    private var compact: Bool { !fit.tall }

    var body: some View {
        Card(title: String(localized: "系统"), icon: "gauge.with.dots.needle.33percent", tint: .gray,
             trailing: snapshot.map { Formatters.uptime($0.uptime).replacingOccurrences(of: String(localized: "已运行"), with: String(localized: "运行")) } ?? "") {
            if let s = snapshot, fit.wide && !fit.tall {
                // 中（宽而矮）：左边 CPU + 走势，右边内存、磁盘、网速
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("CPU").font(.ks(size: 12)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(s.cpu.map(Formatters.percent) ?? "…").font(.ks(size: 24, weight: .semibold, design: .rounded))
                                .foregroundStyle(s.cpu.map { $0 > 0.8 ? Color.red : Color.primary } ?? .secondary)
                        }
                        Sparkline(values: s.cpuHistory, color: s.cpu.map(cpuColor) ?? .purple)
                            .frame(maxHeight: .infinity)
                            .overlay(alignment: .bottomLeading) {
                                if s.cpuHistory.count < 2 { Text("走势收集中").font(.ks(size: 10)).foregroundStyle(.tertiary) }
                            }
                        if let top = s.topCPU.first {
                            line("flame.fill", .orange, top.name, "\(Int(top.cpu.rounded()))%")
                        }
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        memoryBar(s)
                        diskBar(s)
                        Spacer(minLength: 0)
                        line("arrow.up.arrow.down", .teal, s.net.map { "↓ \(Formatters.rate($0.down))" } ?? String(localized: "网速采样中"),
                             s.net.map { "↑ \(Formatters.rate($0.up))" } ?? "")
                    }
                }
            } else if let s = snapshot {
                VStack(alignment: .leading, spacing: 9) {
                    cpu(s)
                    memoryBar(s)
                    diskBar(s)
                    Spacer(minLength: 0)
                    if compact {
                        // 半高：只留最占 CPU 的 App
                        if let top = s.topCPU.first {
                            line("flame.fill", .orange, top.name, "\(Int(top.cpu.rounded()))%")
                        }
                    } else {
                    VStack(alignment: .leading, spacing: 6) {
                        if let b = s.battery {
                            line(b.icon, b.percent < 20 && !b.onAC ? .red : .green, "\(b.percent)%", b.text)
                        }
                        line("arrow.up.arrow.down", .teal, s.net.map { "↓ \(Formatters.rate($0.down))" } ?? String(localized: "网速采样中"),
                             s.net.map { "↑ \(Formatters.rate($0.up))" } ?? "")
                        if fit.wide {
                            // 大：列出最占 CPU 的前 3 个
                            ForEach(Array(s.topCPU.prefix(3).enumerated()), id: \.offset) { _, a in
                                line("flame.fill", .orange, a.name, "\(Int(a.cpu.rounded()))%")
                            }
                        } else if let top = s.topCPU.first {
                            line("flame.fill", .orange, top.name, "\(Int(top.cpu.rounded()))%")
                        }
                    }
                    }
                }
                .clipped()
            } else {
                LoadPlaceholder(loading: true, error: nil)
            }
        }
    }

    private func cpu(_ s: SystemSnapshot) -> some View {
        let color = s.cpu.map(cpuColor) ?? .purple
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("CPU").font(.ks(size: 12)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(s.cpu.map(Formatters.percent) ?? "…").font(.ks(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(s.cpu.map { $0 > 0.8 ? Color.red : Color.primary } ?? .secondary)
            }
            if !compact {
            Sparkline(values: s.cpuHistory, color: color)
                .frame(height: UIScale.s(34))
                .overlay(alignment: .bottomLeading) {
                    if s.cpuHistory.count < 2 {
                        Text("走势收集中").font(.ks(size: 10)).foregroundStyle(.tertiary)
                    }
                }
            Text(s.cpuHistory.count >= 2 ? String(localized: "近 \(s.cpuHistory.count * 15 / 60) 分钟") : " ")
                .font(.ks(size: 10)).foregroundStyle(.tertiary)
            }
        }
    }

    private func memoryBar(_ s: SystemSnapshot) -> some View {
        bar(String(localized: "内存"), value: "\(Formatters.gigabytes(Int64(s.memory.used))) / \(Formatters.gigabytes(Int64(s.memory.total)))",
            tag: pressureText(s.memory.pressure), tagColor: pressureColor(s.memory.pressure),
            fraction: s.memory.total > 0 ? Double(s.memory.used) / Double(s.memory.total) : 0, color: pressureColor(s.memory.pressure))
    }

    private func diskBar(_ s: SystemSnapshot) -> some View {
        bar(String(localized: "磁盘"), value: String(localized: "\(Formatters.gigabytes(s.diskFree)) 可用"), tag: nil, tagColor: .clear,
            fraction: s.diskTotal > 0 ? Double(s.diskTotal - s.diskFree) / Double(s.diskTotal) : 0, color: diskColor(s.diskFree))
    }

    private func bar(_ label: String, value: String, tag: String?, tagColor: Color, fraction: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label).font(.ks(size: 12)).foregroundStyle(.secondary)
                if let tag {
                    Text(tag).font(.ks(size: 9.5, weight: .semibold)).foregroundStyle(tagColor)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Capsule().fill(tagColor.opacity(0.15)))
                }
                Spacer(minLength: 0)
                Text(value).font(.ks(size: 12.5, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(color.gradient).frame(width: max(4, g.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: UIScale.s(5))
        }
    }

    private func line(_ icon: String, _ tint: Color, _ main: String, _ sub: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.ks(size: 10.5, weight: .semibold)).foregroundStyle(tint).frame(width: UIScale.s(16))
            Text(main).font(.ks(size: 12, weight: .medium)).lineLimit(1)
            Spacer(minLength: 2)
            Text(sub).font(.ks(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func pressureText(_ p: Int) -> String { p >= 4 ? String(localized: "压力大") : p >= 2 ? String(localized: "偏紧") : String(localized: "正常") }
    private func diskColor(_ free: Int64) -> Color { free < 30 << 30 ? .red : free < 60 << 30 ? .orange : .green }
    private func pressureColor(_ p: Int) -> Color { p >= 4 ? .red : p >= 2 ? .orange : .blue }
    private func cpuColor(_ v: Double) -> Color { v > 0.8 ? .red : v > 0.5 ? .orange : .purple }
}

/// 迷你走势线（0~100% 按最高值自动放大，最低放大到 25%）
struct Sparkline: View {
    var values: [Double]
    var color: Color

    var body: some View {
        GeometryReader { g in
            // 价格这类窄幅波动只看数据附近，用量这类从 0 画
            let range = ChartScale.domain(values) ?? 0...(max(values.max() ?? 0, 0.25) * 1.15)
            let pts: [CGPoint] = values.enumerated().map { i, v in
                CGPoint(x: values.count > 1 ? g.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0,
                        y: g.size.height * (1 - CGFloat(min(max((v - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1))))
            }
            if pts.count >= 2 {
                ZStack {
                    SmoothCurve.path(pts, closeTo: g.size.height)
                        .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    SmoothCurve.path(pts)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            } else {
                Rectangle().fill(Color.primary.opacity(0.05)).frame(height: UIScale.s(1)).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

struct TrendChart: View {
    struct Point: Identifiable { var label: String; var value: Double; var display: String?; var id: String { label } }
    var points: [Point]
    var color: Color
    var format: (Double) -> String
    var showAverage = true
    var averageText: String?
    @State private var hover: Point?

    private var average: Double? {
        guard showAverage else { return nil }
        let past = points.dropLast()
        return past.isEmpty ? nil : past.map(\.value).reduce(0, +) / Double(past.count)
    }

    var body: some View {
        // 价格这类窄幅波动只看数据附近（不然是一条直线），用量这类从 0 画
        let zoom = ChartScale.domain(points.map(\.value))
        let domain = zoom ?? 0...max((points.map(\.value).max() ?? 0) * 1.05, 0.0001)
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("x", p.label), yStart: .value(String(localized: "值"), domain.lowerBound), yEnd: .value(String(localized: "值"), p.value))
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("x", p.label), y: .value(String(localized: "值"), p.value))
                        .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                if let average {
                    RuleMark(y: .value(String(localized: "日均"), average)).foregroundStyle(Color.gray.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if let hover {
                    RuleMark(x: .value("x", hover.label)).foregroundStyle(Color.primary.opacity(0.25))
                    PointMark(x: .value("x", hover.label), y: .value(String(localized: "值"), hover.value)).foregroundStyle(color).symbolSize(40)
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                            Text("\(ChartLabels.short(hover.label))  \(hover.display ?? format(hover.value))")
                                .font(.ks(size: 11, weight: .medium)).padding(.horizontal, 6).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(.regularMaterial))
                        }
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: domain)
            .chartOverlay { proxy in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let loc):
                            if let x: String = proxy.value(atX: loc.x) { hover = points.first { $0.label == x } }
                        case .ended: hover = nil
                        }
                    }
            }
            .frame(maxHeight: .infinity)
            HStack {
                Text(points.first.map { ChartLabels.short($0.label) } ?? "")
                Spacer()
                if let average { Text("日均 \(averageText ?? format(average))") }
                Spacer()
                Text(points.last.map { ChartLabels.last($0.label) } ?? "")
            }
            .font(.ks(size: 10)).foregroundStyle(.tertiary)
        }
    }
}

/// 横轴标签：日期（yyyy-MM-dd）显示成 12-14，最后一天是今天就写「今天」
enum ChartLabels {
    static func isDate(_ s: String) -> Bool { s.count == 10 && s.dropFirst(4).first == "-" && s.dropFirst(7).first == "-" }

    static func short(_ s: String) -> String { isDate(s) ? String(s.suffix(5)) : s }

    static func last(_ s: String, now: Date = Date()) -> String {
        guard isDate(s) else { return s }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now) == s ? String(localized: "今天") : short(s)
    }

    /// 插件没给 display 时的默认数字格式：整数加千分位，否则两位小数；前后加单位
    static func number(_ v: Double, unit: String?, suffix: String?) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = v.rounded() == v || abs(v) >= 100 ? 0 : 2
        f.minimumFractionDigits = f.maximumFractionDigits
        return (unit ?? "") + (f.string(from: NSNumber(value: v)) ?? "\(v)") + (suffix ?? "")
    }
}

/// 卡片的一页（插件输出的一页换算成能画的东西）
struct CardPage: Identifiable {
    enum Body { case chart(PluginOutput.Chart), stat(PluginOutput.Stat), rows([PluginOutput.Row]), empty }
    var title: String
    var icon: String
    var tint: Color
    var trailing: String
    var body: Body
    var id: String { title }
    var isStat: Bool { if case .stat = body { true } else { false } }

    static func pages(_ out: PluginOutput) -> [CardPage] {
        let cardTint = PluginColor.parse(out.tint) ?? .accentColor
        return out.pages.map { p in
            let b: Body = if let c = p.chart { .chart(c) } else if let st = p.stat { .stat(st) } else if let r = p.rows { .rows(r) } else { .empty }
            return CardPage(title: p.title ?? out.title, icon: p.icon ?? out.icon ?? "puzzlepiece.extension.fill",
                            tint: PluginColor.parse(p.tint) ?? cardTint, trailing: p.value ?? "", body: b)
        }
    }
}

enum Carousel {
    static func next(_ i: Int, count: Int) -> Int { count > 0 ? (i + 1) % count : 0 }
    /// 上下翻页，到头就停（不循环）
    static func step(_ i: Int, by d: Int, count: Int) -> Int { count > 0 ? min(max(i + d, 0), count - 1) : 0 }
}

/// 把滚轮 / 触控板的上下滑动换算成翻页：触控板一次手势只翻一页，忽略惯性；鼠标滚轮每格一页、0.3 秒内不连翻
struct ScrollPager {
    enum Gesture { case began, changed, ended, momentum, wheel }
    private var accumulated: Double = 0
    private var turnedThisGesture = false
    private var lastWheel = Date.distantPast

    /// 返回 +1（下一页）、-1（上一页）或 nil。手指往上推 / 滚轮往下（deltaY < 0）= 下一页
    mutating func feed(deltaY: Double, gesture: Gesture, at now: Date) -> Int? {
        switch gesture {
        case .momentum:
            return nil
        case .wheel:
            guard deltaY != 0, now.timeIntervalSince(lastWheel) > 0.3 else { return nil }
            lastWheel = now
            return deltaY < 0 ? 1 : -1
        case .began, .changed, .ended:
            if gesture == .began { accumulated = 0; turnedThisGesture = false }
            accumulated += deltaY
            defer { if gesture == .ended { accumulated = 0; turnedThisGesture = false } }
            guard !turnedThisGesture, abs(accumulated) >= 20 else { return nil }
            turnedThisGesture = true
            return accumulated < 0 ? 1 : -1
        }
    }
}

/// 鼠标在卡片上时接管滚动事件（只在悬停期间挂监听，移开就撤）。
/// 监听是全 App 的，所以只接管鼠标确实在这张卡片上的事件；万一漏收了「移出」，发现鼠标不在卡片上就自己撤掉，
/// 不然会把设置窗口等别处的滚动全吞掉
@MainActor
final class ScrollPagingMonitor {
    private var monitor: Any?
    private var pager = ScrollPager()
    /// 卡片自己的视图（由 ScrollPagingAnchor 填）
    weak var anchor: NSView?

    static func isOver(_ view: NSView?, window: NSWindow?, locationInWindow: NSPoint) -> Bool {
        guard let view, let window, view.window === window else { return false }
        return view.bounds.contains(view.convert(locationInWindow, from: nil))
    }

    func start(_ onStep: @escaping (Int) -> Void) {
        stop()
        pager = ScrollPager()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self else { return e }
            guard Self.isOver(self.anchor, window: e.window, locationInWindow: e.locationInWindow) else {
                DispatchQueue.main.async { [weak self] in self?.stop() }
                return e
            }
            let gesture: ScrollPager.Gesture
            if e.momentumPhase != [] {
                gesture = .momentum
            } else if e.phase.contains(.began) || e.phase.contains(.mayBegin) {
                gesture = .began
            } else if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
                gesture = .ended
            } else if e.phase.contains(.changed) {
                gesture = .changed
            } else {
                gesture = .wheel
            }
            // 横向为主的滑动不管（留给插件多时的横向滚动）
            guard abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX) || gesture == .ended else { return e }
            if let d = self.pager.feed(deltaY: e.scrollingDeltaY, gesture: gesture, at: Date()) { onStep(d) }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// 插件卡：一页或多页，完全由用户控制翻页——鼠标放在卡上用滚轮 / 触控板上下滑，或点右边的小圆点。记住上次看的页
struct PluginCard: View {
    var state: PluginState
    @Environment(\.widgetFit) private var fit
    @AppStorage private var index: Int
    @State private var forward = true
    @State private var scroll = ScrollPagingMonitor()

    init(state: PluginState) {
        self.state = state
        _index = AppStorage(wrappedValue: 0, "carousel." + (state.id.split(separator: ".").first.map(String.init) ?? state.id))
    }

    private var pages: [CardPage] { state.output.map(CardPage.pages) ?? [] }

    var body: some View {
        let pages = self.pages
        let i = pages.isEmpty ? 0 : min(max(index, 0), pages.count - 1)
        let page = pages.isEmpty ? nil : pages[i]
        Card(title: page?.title ?? state.name, icon: page?.icon ?? "puzzlepiece.extension.fill", tint: page?.tint ?? .gray,
             trailing: page?.trailing ?? "", error: pages.isEmpty ? nil : state.error) {
            if let page {
                HStack(spacing: 8) {
                    Group {
                        // 高卡片：数字页下面接着放下一页（比如天气：气温 + 24 小时走势）
                        if fit.tall, case .stat = page.body, i + 1 < pages.count, !pages[i + 1].isStat {
                            VStack(alignment: .leading, spacing: 10) {
                                PageBody(page: page).frame(maxHeight: UIScale.s(fit.wide ? 120 : 96))
                                PageBody(page: pages[i + 1])
                            }
                        } else {
                            PageBody(page: page)
                        }
                    }
                        .id(page.id)
                        .transition(.asymmetric(insertion: .move(edge: forward ? .bottom : .top).combined(with: .opacity),
                                                removal: .move(edge: forward ? .top : .bottom).combined(with: .opacity)))
                    if pages.count > 1 { dots(current: i, count: pages.count) }
                }
                .clipped()
            } else {
                LoadPlaceholder(loading: state.loading || state.updated == nil && state.error == nil, error: state.error)
            }
        }
        .onHover { inside in
            if inside, pages.count > 1 {
                scroll.start { d in step(d) }
            } else {
                scroll.stop()
            }
        }
        .onDisappear { scroll.stop() }
        .background(ScrollPagingAnchor(monitor: scroll))
        .help(state.output?.detail?.items.isEmpty == false ? String(localized: "点击看明细") : state.output?.open != nil ? String(localized: "点击打开链接") : "")
    }

    /// 每次都从当前页算（悬停开始时捕获的页码会过时）
    private func step(_ d: Int) {
        let n = pages.count
        let current = n == 0 ? 0 : min(max(index, 0), n - 1)
        go(to: Carousel.step(current, by: d, count: n), from: current)
    }

    private func go(to k: Int, from current: Int) {
        guard k != current else { return }
        forward = k > current
        withAnimation(.easeInOut(duration: 0.3)) { index = k }
    }

    private func dots(current: Int, count: Int) -> some View {
        VStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { k in
                Capsule()
                    .fill(k == current ? Color.primary.opacity(0.7) : Color.primary.opacity(0.2))
                    .frame(width: UIScale.s(5), height: k == current ? 14 : 5)
                    .contentShape(Rectangle().inset(by: -5))
                    .onTapGesture { go(to: k, from: current) }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// 一页的内容：折线 / 大数字 / 进度条行
struct PageBody: View {
    var page: CardPage
    @Environment(\.widgetFit) private var fit

    var body: some View {
        switch page.body {
        case .chart(let c) where !fit.wide && !fit.tall:
            // 小：大数字 + 一条细走势线，不画坐标
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Sparkline(values: c.points.map(\.value), color: page.tint)
                    .frame(maxHeight: .infinity)
                if let last = c.points.last {
                    Text(last.display ?? ChartLabels.number(last.value, unit: c.unit, suffix: c.unitSuffix))
                        .font(.ks(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        case .chart(let c):
            TrendChart(points: c.points.map { .init(label: $0.label, value: $0.value, display: $0.display) }, color: page.tint,
                       format: { ChartLabels.number($0, unit: c.unit, suffix: c.unitSuffix) },
                       showAverage: c.average ?? false, averageText: c.averageText)
        case .stat(let st):
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Text(st.text).font(.ks(size: fit.tall && fit.wide ? 46 : 34, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                if let sub = st.subtitle { Text(sub).font(.ks(size: 12)).foregroundStyle(.secondary).lineLimit(2) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .rows(let rows):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(rows.prefix(fit.tall ? (fit.wide ? 8 : 6) : 3).enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(r.label).font(.ks(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text(r.value).font(.ks(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
                            if let d = r.detail { Text(d).font(.ks(size: 11)).foregroundStyle(.tertiary) }
                        }
                        if let p = r.progress {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.1))
                                    Capsule().fill((PluginColor.parse(r.tint) ?? page.tint).gradient)
                                        .frame(width: max(g.size.width * min(max(p, 0), 1), 4))
                                }
                            }
                            .frame(height: UIScale.s(5))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        case .empty:
            Spacer()
        }
    }
}

struct LoadPlaceholder: View {
    var loading: Bool
    var error: String?

    var body: some View {
        Group {
            if let error {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").font(.ks(size: 18)).foregroundStyle(.orange)
                    Text(error).font(.ks(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 8)
            } else if loading {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 把卡片的 NSView 交给滚轮监听，用来判断鼠标是不是在这张卡片上
struct ScrollPagingAnchor: NSViewRepresentable {
    let monitor: ScrollPagingMonitor
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        monitor.anchor = v
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) { monitor.anchor = nsView }
}
