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
                VStack(alignment: .leading, spacing: fit.tall ? 16 : 10) {
                    ForEach(Array(out.pages.enumerated()), id: \.offset) { _, page in
                        ProviderBlock(page: page, color: Self.color(for: page.title ?? ""), showReset: fit.wide)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                LoadPlaceholder(loading: state?.loading ?? true, error: state?.error)
            }
        }
        .help(String(localized: "点击看明细"))
    }
}

private struct ProviderBlock: View {
    let page: PluginOutput.Page
    let color: Color
    let showReset: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(page.title ?? "").font(.ks(size: 12, weight: .semibold))
                if let plan = page.value, !plan.isEmpty {
                    Text(plan).font(.ks(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Spacer(minLength: 0)
            }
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
                    Capsule().fill(color.gradient).frame(width: max(4, g.size.width * min(1, max(0, progress))))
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
