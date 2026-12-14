import SwiftUI

/// Raycast 式「列表 + 详情」：左边按天，右边是选中那天；↑↓ 在搜索框里就能切换
struct DayListDetail<Row: View, Detail: View>: View {
    var count: Int
    @Binding var selection: Int
    @ViewBuilder var row: (Int) -> Row
    @ViewBuilder var detail: (Int) -> Detail

    var body: some View {
        let sel = count == 0 ? 0 : min(selection, count - 1)
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(0..<count, id: \.self) { i in
                            row(i)
                                .padding(.horizontal, 10).frame(height: UIScale.s(32))
                                .background(RoundedRectangle(cornerRadius: 7).fill(i == sel ? Color.primary.opacity(0.1) : .clear))
                                .contentShape(Rectangle())
                                .onTapGesture { selection = i }
                                .id(i)
                        }
                    }
                    .padding(8)
                    .thinScroller()
                }
                .onChange(of: selection) { _, i in withAnimation(.easeOut(duration: 0.1)) { proxy.scrollTo(i) } }
            }
            .frame(width: UIScale.s(250))
            Rectangle().fill(Color.primary.opacity(0.08)).frame(width: UIScale.s(1))
            ScrollView {
                if count > 0 { detail(sel).frame(maxWidth: .infinity, alignment: .leading).padding(18).thinScroller() }
            }
        }
    }
}

private func stat(_ title: String, _ value: String, _ sub: String? = nil, color: Color = .primary) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.ks(size: 11)).foregroundStyle(.secondary)
        Text(value).font(.ks(size: 22, weight: .semibold, design: .rounded)).foregroundStyle(color)
        if let sub { Text(sub).font(.ks(size: 11)).foregroundStyle(.secondary) }
    }
    .frame(maxWidth: .infinity, minHeight: UIScale.s(64), alignment: .topLeading)
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
}

/// 插件的详情页：左边列表，右边选中那一项的数字格、表格、提醒和备注
struct PluginDetailView: View {
    var items: [PluginOutput.DetailItem]
    @Binding var selection: Int

    var body: some View {
        DayListDetail(count: items.count, selection: $selection) { i in
            let it = items[i]
            HStack(spacing: 6) {
                if let tint = PluginColor.parse(it.tint) { Circle().fill(tint).frame(width: UIScale.s(6), height: UIScale.s(6)) }
                Text(it.title).monospacedDigit().lineLimit(1)
                if let sub = it.subtitle { Text(sub).foregroundStyle(.tertiary).lineLimit(1) }
                if let badge = it.badge {
                    Text(badge).font(.ks(size: 10)).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.1)))
                }
                Spacer()
                if let v = it.value { Text(v).font(.ks(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1) }
            }
            .font(.ks(size: 13))
        } detail: { i in
            detail(items[i])
        }
    }

    private func detail(_ it: PluginOutput.DetailItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let stats = it.stats, !stats.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: min(stats.count, 3)), spacing: 10) {
                    ForEach(Array(stats.enumerated()), id: \.offset) { _, s in stat(s.title, s.value, s.sub) }
                }
            }
            if let w = it.warning {
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.ks(size: 12)).foregroundStyle(.red)
            }
            if let t = it.table, !t.rows.isEmpty { table(t) }
            if let note = it.note { Text(note).font(.ks(size: 11)).foregroundStyle(.tertiary) }
        }
    }

    private func table(_ t: PluginOutput.Table) -> some View {
        VStack(spacing: 0) {
            row(t.columns, header: true)
            ForEach(Array(t.rows.enumerated()), id: \.offset) { _, r in
                Rectangle().fill(Color.primary.opacity(0.06)).frame(height: UIScale.s(1))
                row(r, header: false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    /// 第一列靠左占满，其余列靠右
    private func row(_ cells: [String], header: Bool) -> some View {
        HStack {
            ForEach(Array(cells.enumerated()), id: \.offset) { k, c in
                if k == 0 {
                    Text(c).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                } else {
                    Text(c).frame(minWidth: UIScale.s(60), alignment: .trailing).lineLimit(1)
                }
            }
        }
        .font(.ks(size: header ? 11 : 12, weight: header ? .medium : .regular)).monospacedDigit()
        .foregroundStyle(header ? .secondary : .primary)
        .padding(.horizontal, 10).frame(height: header ? 26 : 30)
    }
}

/// 详情页路由
struct WidgetDetailView: View {
    @ObservedObject var store: WidgetDataStore
    var route: LauncherRoute
    @Binding var selection: Int

    var body: some View {
        switch route {
        case .home, .ai: EmptyView()
        case .plugin(let id, _):
            if let s = store.plugin(id), let items = s.output?.detail?.items {
                PluginDetailView(items: items, selection: $selection)
            } else {
                LoadPlaceholder(loading: store.plugin(id)?.loading ?? false, error: store.plugin(id)?.error ?? String(localized: "这个插件已经不在了"))
            }
        }
    }
}
