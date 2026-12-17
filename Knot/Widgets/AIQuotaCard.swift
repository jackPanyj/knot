import SwiftUI

/// 「AI 额度」卡：每家一个小标题（名字、套餐），下面两根进度条（5 小时、本周），右上角是今天用了多少 token
struct AIQuotaCard: View {
    let state: PluginState?
    @Environment(\.widgetFit) private var fit

    static func color(for provider: String) -> Color {
        switch provider {
        case "Claude": Color(red: 0.85, green: 0.47, blue: 0.34)
        case "Codex": Color(red: 0.25, green: 0.58, blue: 0.98)
        default: .accentColor
        }
    }

    var body: some View {
        Card(title: BuiltinWidget.aiQuota.title, icon: BuiltinWidget.aiQuota.icon, tint: .indigo,
             trailing: state?.output?.trailing ?? "", error: state?.output == nil ? nil : state?.error) {
            if let out = state?.output {
                if out.pages.count == 1, let page = out.pages.first, (page.rows ?? []).contains(where: { $0.progress != nil }) {
                    // 只有一家：两个圆环并排，填满整张卡
                    SingleProvider(page: page, color: Self.color(for: page.title ?? ""), showReset: fit.wide || fit.tall,
                                   maxRings: fit.wide ? 3 : 2)
                } else {
                    VStack(alignment: .leading, spacing: fit.tall ? 16 : 10) {
                        ForEach(Array(out.pages.enumerated()), id: \.offset) { _, page in
                            ProviderBlock(page: page, color: Self.color(for: page.title ?? ""), showReset: fit.wide)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            } else {
                LoadPlaceholder(loading: state?.loading ?? true, error: state?.error)
            }
        }
        .help(String(localized: "点击看明细"))
    }
}

/// 只有一家时：标题一行，下面「5 小时」「本周」两个圆环；宽卡片再放按模型算的（如 Fable），窄卡片放不下就只在详情里看
private struct SingleProvider: View {
    let page: PluginOutput.Page
    let color: Color
    let showReset: Bool
    let maxRings: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProviderTitle(name: page.title ?? "", plan: page.value, color: color)
            HStack(spacing: 0) {
                ForEach(Array((page.rows ?? []).filter { $0.progress != nil }.prefix(maxRings).enumerated()), id: \.offset) { _, row in
                    if let p = row.progress {
                        QuotaRing(label: row.label, value: row.value, reset: showReset ? row.detail : nil, progress: p,
                                  color: PluginColor.parse(row.tint) ?? color, warn: row.tint != nil)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct QuotaRing: View {
    let label: String
    let value: String
    let reset: String?
    let progress: Double
    let color: Color
    let warn: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: UIScale.s(7))
                Circle().trim(from: 0, to: min(1, max(0.005, progress)))
                    .stroke(color.gradient, style: StrokeStyle(lineWidth: UIScale.s(7), lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(value).font(.ks(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(warn ? color : .primary)
                    Text(label).font(.ks(size: 9.5)).foregroundStyle(.secondary)
                }
            }
            // 三个圆环时小卡片放不下 68 点宽：按可用宽度缩小，最大 68
            .frame(maxWidth: UIScale.s(68), maxHeight: UIScale.s(68))
            .aspectRatio(1, contentMode: .fit)
            .padding(.horizontal, 3)
            if let reset {
                Text(reset).font(.ks(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

private struct ProviderTitle: View {
    let name: String
    let plan: String?
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name).font(.ks(size: 12, weight: .semibold))
            if let plan, !plan.isEmpty {
                Text(plan).font(.ks(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ProviderBlock: View {
    let page: PluginOutput.Page
    let color: Color
    let showReset: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProviderTitle(name: page.title ?? "", plan: page.value, color: color)
            ForEach(Array((page.rows ?? []).enumerated()), id: \.offset) { _, row in
                if let p = row.progress {
                    QuotaBar(label: row.label, value: row.value, reset: showReset ? row.detail : nil, progress: p,
                             color: PluginColor.parse(row.tint) ?? color, warn: row.tint != nil)
                } else if let msg = row.detail {
                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                        .font(.ks(size: 10.5)).foregroundStyle(.orange).lineLimit(2)
                }
            }
        }
    }
}

private struct QuotaBar: View {
    let label: String
    let value: String
    let reset: String?
    let progress: Double
    let color: Color
    let warn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.ks(size: 10.5)).foregroundStyle(.secondary)
                .frame(width: UIScale.s(36), alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(color.gradient).frame(width: progress > 0 ? max(4, g.size.width * min(1, progress)) : 0)
                }
            }
            .frame(height: UIScale.s(6))
            Text(value).font(.ks(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(warn ? color : .primary)
                .frame(width: UIScale.s(36), alignment: .trailing)
            if let reset {
                Text(reset).font(.ks(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    .frame(width: UIScale.s(96), alignment: .trailing)
            }
        }
    }
}
