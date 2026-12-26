import SwiftUI

/// 「AI 额度」卡：每家一列（名字、套餐），下面是圆环（5 小时、本周，用过的按模型额度），右上角是今天的 token 和相当于 API 多少钱。
/// 宽卡片一页放两家、窄卡片一页一家；放不下时鼠标放在卡上上下滚动翻页，或点右边的小圆点
struct AIQuotaCard: View {
    let state: PluginState?
    @Environment(\.widgetFit) private var fit
    @AppStorage("carousel.aiQuota") private var index = 0
    @State private var forward = true
    @State private var scroll = ScrollPagingMonitor()

    static func color(for provider: String) -> Color {
        switch provider {
        case "Claude": Color(red: 0.85, green: 0.47, blue: 0.34)
        case "Codex": Color(red: 0.25, green: 0.58, blue: 0.98)
        default: .accentColor
        }
    }

    /// 每页放哪几家：宽或高的卡片两家（宽而矮左右并排，高的上下叠），又窄又矮的一家
    nonisolated static func pages(count: Int, wide: Bool, tall: Bool = false) -> [[Int]] {
        let per = wide || tall ? 2 : 1
        return stride(from: 0, to: count, by: per).map { Array($0..<min($0 + per, count)) }
    }

    /// 一列最多几个圆环：宽卡片只有一家时 3 个，其余 2 个（按模型的额度放不下就只在详情里看）
    nonisolated static func maxRings(columns: Int, wide: Bool) -> Int { wide && columns == 1 ? 3 : 2 }

    /// 窄卡片放不下「今 7.5 亿 · $331」：去掉「今」
    nonisolated static func trailing(_ s: String?, wide: Bool) -> String {
        guard let s else { return "" }
        let today = String(localized: "今 ")
        return !wide && s.contains(" · ") && s.hasPrefix(today) ? String(s.dropFirst(today.count)) : s
    }

    /// 周榜名次的小标签只放宽卡片：窄卡片标题栏放不下
    nonisolated static func badge(_ s: String?, wide: Bool) -> String? { wide ? s : nil }

    private var providers: [PluginOutput.Page] { state?.output?.pages ?? [] }

    var body: some View {
        let providers = self.providers
        let pages = Self.pages(count: providers.count, wide: fit.wide, tall: fit.tall)
        let i = pages.isEmpty ? 0 : min(max(index, 0), pages.count - 1)
        Card(title: BuiltinWidget.aiQuota.title, icon: BuiltinWidget.aiQuota.icon, tint: .indigo,
             trailing: Self.trailing(state?.output?.trailing, wide: fit.wide),
             badge: Self.badge(state?.output?.badge, wide: fit.wide),
             badgeAction: { NSWorkspace.shared.open(TokscaleBoard.leaderboardURL) },
             badgeHelp: String(localized: "在浏览器里打开 tokscale 周榜"),
             error: state?.output == nil ? nil : state?.error) {
            if state?.output != nil, !pages.isEmpty {
                HStack(spacing: 8) {
                    AIQuotaPage(providers: pages[i].map { providers[$0] }, wide: fit.wide, large: fit.tall)
                    .id(i)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .bottom : .top).combined(with: .opacity),
                                            removal: .move(edge: forward ? .top : .bottom).combined(with: .opacity)))
                    if pages.count > 1 { dots(current: i, count: pages.count) }
                }
                .clipped()
            } else {
                LoadPlaceholder(loading: state?.loading ?? true, error: state?.error)
            }
        }
        .onHover { inside in
            if inside, pages.count > 1 { scroll.start { step($0) } } else { scroll.stop() }
        }
        .onDisappear { scroll.stop() }
        .background(ScrollPagingAnchor(monitor: scroll))
        .help(String(localized: "点击看明细"))
    }

    /// 每次都从当前页算（悬停开始时捕获的页码会过时）
    private func step(_ d: Int) {
        let n = Self.pages(count: providers.count, wide: fit.wide, tall: fit.tall).count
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

/// 一页：一家，或两家（矮卡片左右并排、高卡片上下叠），中间一条细线
struct AIQuotaPage: View {
    let providers: [PluginOutput.Page]
    let wide: Bool
    /// 高卡片：上下叠，每家一整行
    let large: Bool

    var body: some View {
        let layout = large ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(Array(providers.enumerated()), id: \.offset) { k, page in
                if k > 0 {
                    if large {
                        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.horizontal, 4)
                    } else {
                        Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1).padding(.vertical, 4)
                    }
                }
                ProviderColumn(page: page, color: AIQuotaCard.color(for: page.title ?? ""),
                               maxRings: AIQuotaCard.maxRings(columns: large ? 1 : providers.count, wide: wide),
                               ringSize: large ? (wide ? 76 : 62) : 58)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 一家一列：上面名字和套餐，下面圆环居中；读不到的只写原因
private struct ProviderColumn: View {
    let page: PluginOutput.Page
    let color: Color
    let maxRings: Int
    let ringSize: CGFloat

    var body: some View {
        let rings = (page.rows ?? []).filter { $0.progress != nil }.prefix(maxRings)
        VStack(spacing: UIScale.s(10)) {
            ProviderTitle(name: page.title ?? "", plan: page.value, note: page.note, color: color)
            if rings.isEmpty {
                ForEach(Array((page.rows ?? []).enumerated()), id: \.offset) { _, row in
                    if let msg = row.detail {
                        Label(msg, systemImage: "exclamationmark.triangle.fill")
                            .font(.ks(size: 10.5)).foregroundStyle(.orange).lineLimit(3).multilineTextAlignment(.center)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: UIScale.s(ringSize >= 70 ? 20 : 12)) {
                    ForEach(Array(rings.enumerated()), id: \.offset) { _, row in
                        QuotaRing(label: row.label, value: row.value, reset: row.detail, progress: row.progress ?? 0,
                                  color: PluginColor.parse(row.tint) ?? color, warn: row.tint != nil, size: ringSize)
                    }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct QuotaRing: View {
    let label: String
    let value: String
    let reset: String?
    let progress: Double
    let color: Color
    let warn: Bool
    let size: CGFloat

    var body: some View {
        let line = UIScale.s(size >= 70 ? 7 : 6)
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: line)
                if progress > 0 {
                    Circle().trim(from: 0, to: min(1, max(0.01, progress)))
                        .stroke(color.gradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing: 0) {
                    Text(value).font(.ks(size: size >= 70 ? 18 : 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(warn ? color : .primary).lineLimit(1).minimumScaleFactor(0.7)
                    Text(label).font(.ks(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, line)
            }
            .frame(width: UIScale.s(size), height: UIScale.s(size))
            if let reset {
                Text(reset).font(.ks(size: 9.5)).foregroundStyle(.tertiary).lineLimit(1).fixedSize()
            }
        }
    }
}

private struct ProviderTitle: View {
    let name: String
    let plan: String?
    /// 不是刚查到的数据：写明是几点的
    let note: String?
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name).font(.ks(size: 12, weight: .semibold)).lineLimit(1)
            if let plan, !plan.isEmpty {
                Text(plan).font(.ks(size: 9.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            if let note {
                Text(note).font(.ks(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}
