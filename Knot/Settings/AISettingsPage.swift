import SwiftUI

/// 设置 → AI：管理 AI 服务（类似 Raycast 的 Providers），以及问 AI 默认用的模型
struct AISettingsPage: View {
    @ObservedObject var settings: AppSettings
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 6) {
                    List(selection: $selection) {
                        ForEach($settings.aiProviders) { $p in
                            HStack(spacing: 8) {
                                Toggle("", isOn: $p.enabled).labelsHidden()
                                Image(systemName: ServiceStyle.icon(p.kind)).foregroundStyle(ServiceStyle.tint(p.kind)).frame(width: 16)
                                Text(p.name)
                                Spacer()
                                Text(p.kind.title).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(p.id)
                        }
                        .onMove { settings.aiProviders.move(fromOffsets: $0, toOffset: $1) }
                    }
                    .frame(width: 240)
                    HStack {
                        Menu {
                            ForEach(AIProvider.Kind.allCases, id: \.self) { k in
                                Button(k.title) { add(k) }
                            }
                        } label: { Image(systemName: "plus") }
                        .menuStyle(.borderlessButton).fixedSize()
                        Button { remove() } label: { Image(systemName: "minus") }
                            .buttonStyle(.borderless).disabled(selection == nil)
                        Spacer()
                    }
                }
                if let i = settings.aiProviders.firstIndex(where: { $0.id == selection }) {
                    ProviderEditor(provider: $settings.aiProviders[i])
                } else {
                    Text("选中左边的服务进行设置；点 + 添加 OpenAI、DeepSeek、Ollama 等")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("问 AI 的规则").font(.headline)
                TextEditor(text: $settings.aiInstructions)
                    .font(.system(size: 13)).frame(height: 54)
                    .scrollContentBackground(.hidden)
                    .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                Toggle("同时附带 ~/.claude/CLAUDE.md（很大：每次多约 2 万 token，回答会慢几秒）", isOn: $settings.aiIncludeClaudeMD)
                    .font(.callout)
                Text("只用于启动器问 AI，不影响翻译。").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("启动器问 AI 默认用")
                Picker("", selection: $settings.quickAIModel) {
                    ForEach(settings.modelChoices, id: \.self) { c in
                        Text(c.title(in: settings.aiProviders)).tag(Optional(c))
                    }
                }
                .labelsHidden().frame(maxWidth: 320)
                Spacer()
            }
        }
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

private struct ProviderEditor: View {
    @Binding var provider: AIProvider
    @State private var key = ""
    @State private var modelsText = ""
    @State private var status: String?
    @State private var busy = false

    var body: some View {
        Form {
            TextField("名称", text: $provider.name)
            if provider.kind == .claudeSubscription {
                TextField("claude 路径", text: optional($provider.binaryPath), prompt: Text(AIProvider.defaultClaudePath))
                Text("用本机已登录的 Claude Code，走你的 Claude 订阅额度（和 Claude Code 共用），不用 key。")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                if provider.kind != .anthropic {
                    TextField("Base URL", text: optional($provider.baseURL), prompt: Text(provider.kind.defaultBaseURL ?? "https://…/v1"))
                }
                if provider.kind.needsKey || provider.kind == .openAICompatible {
                    SecureField("API key（存在钥匙串）", text: $key)
                        .onChange(of: key) { _, v in Keychain.set(v.isEmpty ? nil : v, account: provider.id.uuidString) }
                }
                if provider.kind == .ollama {
                    Text("本机 Ollama 不用 key。先在终端 ollama pull 一个模型，再点「获取模型」。").font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("模型") {
                TextField("用逗号或换行分隔", text: $modelsText, axis: .vertical)
                    .lineLimit(2...5)
                    .onChange(of: modelsText) { _, v in provider.models = AIProvider.models(fromText: v) }
                HStack {
                    if provider.kind != .claudeSubscription {
                        Button("获取模型") { fetch() }.disabled(busy)
                    }
                    Button("测试") { test() }.disabled(busy || provider.models.isEmpty)
                    if busy { ProgressView().controlSize(.small) }
                    if let status { Text(status).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
        .onChange(of: provider.id) { _, _ in load() }
    }

    private func load() {
        key = Keychain.get(account: provider.id.uuidString) ?? ""
        modelsText = AIProvider.text(fromModels: provider.models)
        status = nil
    }

    private func fetch() {
        busy = true; status = nil
        let p = provider
        Task {
            do {
                let ms = try await AIClient.fetchModels(provider: p)
                provider.models = ms
                modelsText = AIProvider.text(fromModels: ms)
                status = String(localized: "取到 \(ms.count) 个模型")
            } catch { status = String(localized: "获取失败：\(error.localizedDescription)") }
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
                let secs = String(format: "%.1f", Date().timeIntervalSince(start))
                status = String(localized: "✓ \(model) 可用，\(secs) 秒：\(String(last.prefix(20)))")
            } catch { status = "✗ \(error.localizedDescription)" }
            busy = false
        }
    }

    private func optional(_ b: Binding<String?>) -> Binding<String> {
        Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
    }
}
