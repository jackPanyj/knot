import SwiftUI

/// 设置 → AI：管理 AI 服务（类似 Raycast 的 Providers），以及问 AI 默认用的模型
struct AISettingsPage: View {
    @ObservedObject var settings: AppSettings
    @State private var selection: UUID?

    var body: some View {
        Form {
            Section("启动器问 AI") {
                Picker("默认用", selection: $settings.quickAIModel) {
                    ForEach(settings.modelChoices, id: \.self) { c in
                        Text(c.title(in: settings.aiProviders)).tag(Optional(c))
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("回答规则")
                    TextEditor(text: $settings.aiInstructions)
                        .font(.system(size: 13)).frame(height: 54)
                        .scrollContentBackground(.hidden)
                        .padding(4).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
                Toggle("同时附带 ~/.claude/CLAUDE.md", isOn: $settings.aiIncludeClaudeMD)
                    .help("文件很大：每次多约 2 万 token，回答会慢几秒")
            }
            Section {
                ForEach($settings.aiProviders) { $p in
                    ServiceListRow(icon: ServiceStyle.icon(p.kind), tint: ServiceStyle.tint(p.kind), name: p.name, subtitle: p.kind.title,
                                   enabled: $p.enabled, selected: p.id == selection) { selection = p.id }
                }
                Menu("添加服务…") {
                    ForEach(AIProvider.Kind.allCases, id: \.self) { k in
                        Button(k.title) { add(k) }
                    }
                }
                .menuStyle(.borderlessButton).fixedSize()
            } header: {
                Text("AI 服务")
            } footer: {
                Text("翻译和问 AI 都从这里选服务。点一个服务修改设置。").font(.caption).foregroundStyle(.secondary)
            }
            if let i = settings.aiProviders.firstIndex(where: { $0.id == selection }) {
                Section(settings.aiProviders[i].name) {
                    ProviderEditor(provider: $settings.aiProviders[i], update: settings.updateProvider, remove: remove)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { if selection == nil { selection = settings.aiProviders.first?.id } }
    }

    private func add(_ kind: AIProvider.Kind) {
        let p = AIProvider.make(kind)
        settings.aiProviders.append(p)
        selection = p.id
    }

    private func remove() {
        guard let id = selection else { return }
        settings.aiProviders.removeAll { $0.id == id }
        Keychain.set(nil, account: id.uuidString)
        selection = settings.aiProviders.first?.id
    }
}

/// 服务列表的一行：图标、名字、开关；点一下选中，下面显示它的设置（AI 页、翻译页共用）
struct ServiceListRow: View {
    var icon: String
    var tint: Color
    var name: String
    var subtitle: String?
    @Binding var enabled: Bool
    var selected: Bool
    var select: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(RoundedRectangle(cornerRadius: 5).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                if let subtitle, subtitle != name {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if selected { Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary) }
            Toggle("", isOn: $enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
    }
}

private struct ProviderEditor: View {
    @Binding var provider: AIProvider
    var update: (UUID, (inout AIProvider) -> Void) -> Void
    var remove: () -> Void
    /// 现在显示的是哪个服务。请求回来时用它判断换没换，不能读 provider（服务删掉后再读会越界崩溃）
    @State private var shownID: UUID?
    @State private var key = ""
    @State private var keyField = SecretField()
    @State private var modelsText = ""
    @State private var status: String?
    @State private var busy = false

    var body: some View {
        Group {
            TextField("名称", text: $provider.name)
            if provider.kind == .claudeSubscription {
                TextField("claude 路径", text: optional($provider.binaryPath), prompt: Text(AIProvider.defaultClaudePath))
                    .truncationMode(.head)
                Text("用本机已登录的 Claude Code，走 Claude 订阅额度，不用 key。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                if provider.kind != .anthropic {
                    TextField("Base URL", text: optional($provider.baseURL), prompt: Text(provider.kind.defaultBaseURL ?? "https://…/v1"))
                }
                if provider.kind.needsKey || provider.kind == .openAICompatible {
                    SecureField("API key（存在钥匙串）", text: $key)
                        .onChange(of: key) { _, v in
                            if keyField.shouldSave(v) { Keychain.set(v.isEmpty ? nil : v, account: provider.id.uuidString) }
                        }
                    if keyField.unreadable {
                        Text("钥匙串暂时读不了，已保存的 key 没有动。").font(.caption).foregroundStyle(.orange)
                    }
                }
                if provider.kind == .ollama {
                    Text("本机 Ollama 不用 key。先在终端 ollama pull 一个模型，再点「获取模型」。").font(.callout).foregroundStyle(.secondary)
                }
            }
            TextField("模型", text: $modelsText, prompt: Text("用逗号分隔，如 haiku, sonnet"), axis: .vertical)
                .lineLimit(1...4)
                .onChange(of: modelsText) { _, v in provider.models = AIProvider.models(fromText: v) }
            HStack {
                if provider.kind != .claudeSubscription {
                    Button("获取模型") { fetch() }.disabled(busy)
                }
                Button("测试") { test() }.disabled(busy || provider.models.isEmpty)
                if busy { ProgressView().controlSize(.small) }
                if let status { Text(status).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                Spacer()
                Button("删除这个服务", role: .destructive, action: remove).buttonStyle(.borderless).foregroundStyle(.red)
            }
        }
        .onAppear(perform: load)
        .onChange(of: provider.id) { _, _ in load() }
    }

    private func load() {
        key = keyField.load { try Keychain.read(account: provider.id.uuidString) }
        modelsText = AIProvider.text(fromModels: provider.models)
        shownID = provider.id
        status = nil
        busy = false
    }

    private func fetch() {
        busy = true; status = nil
        let p = provider
        Task {
            do {
                let ms = try await AIClient.fetchModels(provider: p)
                update(p.id) { $0.models = ms }
                guard shownID == p.id else { return }
                modelsText = AIProvider.text(fromModels: ms)
                status = String(localized: "取到 \(ms.count) 个模型")
            } catch {
                guard shownID == p.id else { return }
                status = String(localized: "获取失败：\(error.localizedDescription)")
            }
            busy = false
        }
    }

    private func test() {
        busy = true; status = nil
        let p = provider, model = provider.models[0], start = Date()
        Task {
            do {
                var last = ""
                for try await s in AIClient.stream(provider: p, model: model, system: "Reply with one short word.", text: "ping") { last = s }
                guard shownID == p.id else { return }
                let secs = String(format: "%.1f", Date().timeIntervalSince(start))
                status = String(localized: "✓ \(model) 可用，\(secs) 秒：\(String(last.prefix(20)))")
            } catch {
                guard shownID == p.id else { return }
                status = "✗ \(error.localizedDescription)"
            }
            busy = false
        }
    }

    private func optional(_ b: Binding<String?>) -> Binding<String> {
        Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
    }
}
