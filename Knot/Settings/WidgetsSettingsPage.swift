import AppKit
import SwiftUI

/// 设置 → 小组件：启动器首页显示哪些卡、什么顺序；天气城市；插件文件夹
struct WidgetsSettingsPage: View {
    @ObservedObject var settings: AppSettings
    var store: WidgetDataStore?
    @State private var plugins: [PluginFile] = []

    private var layout: [String] { settings.widgetLayout ?? WidgetLayout.defaultLayout }

    /// 按当前尺寸摆一遍，看哪些放不下（插件文件不在的不占位）
    private var hidden: Set<String> {
        let ids = Set(plugins.map(\.id))
        let present = layout.filter { BuiltinWidget(id: $0) != nil || ids.contains($0) }
        return Set(WidgetGrid.pack(present, size: settings.widgetSize).hidden)
    }

    var body: some View {
        Form {
            Section {
                let hidden = self.hidden
                ForEach(Array(layout.enumerated()), id: \.element) { i, id in
                    HStack(spacing: 10) {
                        icon(id)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(title(id))
                                if hidden.contains(id) {
                                    Text("放不下，不显示").font(.caption2).foregroundStyle(.secondary)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                                }
                            }
                            Text(subtitle(id)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .opacity(hidden.contains(id) ? 0.5 : 1)
                        Spacer()
                        Picker("", selection: Binding(get: { settings.widgetSize(id) }, set: { settings.setWidgetSize($0, for: id) })) {
                            ForEach(WidgetSize.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                        .help("小 = 1 格，中 = 横 2 格，大 = 2×2")
                        Button { move(i, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless).disabled(i == 0).help("往前挪")
                        Button { move(i, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless).disabled(i == layout.count - 1).help("往后挪")
                        Button { remove(id) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                            .buttonStyle(.borderless).help("从首页移除")
                    }
                }
                Menu {
                    let builtins = BuiltinWidget.selectable.filter { !layout.contains($0.id) }
                    let extra = plugins.filter { !layout.contains($0.id) }
                    if builtins.isEmpty && extra.isEmpty { Text("都已经加上了") }
                    ForEach(builtins, id: \.self) { b in
                        Button { add(b.id) } label: { Label(b.title, systemImage: b.icon) }
                    }
                    if !extra.isEmpty { Divider() }
                    ForEach(extra) { f in
                        Button { add(f.id) } label: { Label(f.name, systemImage: "puzzlepiece.extension") }
                    }
                } label: {
                    Label("添加小组件", systemImage: "plus")
                }
                .fixedSize()
            } header: {
                Text("启动器首页")
            } footer: {
                Text("首页是 4 列 × 2 排的格子，和 iPhone 一样：小占 1 格，中横占 2 格，大占 2×2。按这里的顺序往格子里放，放不下的不显示；只用到 1 排或 3 列时会铺满。卡片内容会按实际大小变多变少。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("天气") {
                TextField("城市", text: $settings.weatherCity, prompt: Text("留空自动定位，或填 深圳 / Tokyo"))
                if settings.weatherCity.trimmingCharacters(in: .whitespaces).isEmpty {
                    LocatorStatus(locator: .shared)
                }
                Text("数据来自 Open-Meteo（免费，不用 key），中英文城市名都行。自动定位只发大概位置（约一公里）给天气服务。").font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("打开插件文件夹") { openFolder() }
                    Button("插件写法") { NSWorkspace.shared.open(PluginFile.folder.appendingPathComponent("README.md")) }
                    Spacer()
                    Button("重新扫描") { plugins = PluginFile.discover() }
                }
            } header: {
                Text("自定义插件")
            } footer: {
                Text("往 ~/.config/knot/widgets 放一个脚本（bash、Python、Node 都行），输出一段 JSON 就是一张卡，放进去会自动加到首页。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { plugins = PluginFile.discover() }
    }

    private func title(_ id: String) -> String {
        if let b = BuiltinWidget(id: id) { return b.title }
        return store?.plugin(id)?.output?.title ?? id
    }

    private func subtitle(_ id: String) -> String {
        if let b = BuiltinWidget(id: id) { return String(localized: "内置 · ") + b.summary }
        return plugins.contains { $0.id == id } ? String(localized: "插件 · \(id)") : String(localized: "插件 · 文件已经不在了")
    }

    private func icon(_ id: String) -> some View {
        let name = BuiltinWidget(id: id)?.icon ?? "puzzlepiece.extension.fill"
        let tint: Color = BuiltinWidget(id: id) == nil ? .gray : .indigo
        return Image(systemName: name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 22, height: 22).background(RoundedRectangle(cornerRadius: 5).fill(tint.gradient))
    }

    private func move(_ i: Int, by d: Int) {
        var l = layout
        let j = i + d
        guard l.indices.contains(j) else { return }
        l.swapAt(i, j)
        settings.widgetLayout = l
    }

    private func remove(_ id: String) { settings.widgetLayout = layout.filter { $0 != id } }

    private func add(_ id: String) {
        settings.widgetLayout = layout + [id]
        if !BuiltinWidget.allCases.map(\.id).contains(id), !settings.knownPlugins.contains(id) { settings.knownPlugins.append(id) }
    }

    private func openFolder() {
        try? FileManager.default.createDirectory(at: PluginFile.folder, withIntermediateDirectories: true)
        try? PluginInstaller.installDefaultsIfNeeded()
        NSWorkspace.shared.open(PluginFile.folder)
    }
}

/// 城市留空时：显示定位到了哪里，没权限就给个去开的按钮
private struct LocatorStatus: View {
    @ObservedObject var locator: WeatherLocator

    var body: some View {
        switch locator.status {
        case .located(let name):
            Label("自动定位：\(name)", systemImage: "location.fill").foregroundStyle(.secondary)
        case .denied:
            HStack {
                Label("定位权限没开，天气用不了自动定位", systemImage: "location.slash").foregroundStyle(.orange)
                Spacer()
                Button("去打开") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                }
            }
        case .failed:
            Label("这次没拿到位置，过一会儿会再试", systemImage: "location").foregroundStyle(.secondary)
        case .unknown:
            Label("第一次显示天气时会请求定位权限", systemImage: "location").foregroundStyle(.secondary)
        }
    }
}
