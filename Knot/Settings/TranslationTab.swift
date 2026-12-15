import SwiftUI

/// 设置 → 翻译：同时开哪些翻译服务。AI 翻译选「AI 服务 · 模型」，key 和地址在 AI 页配
struct TranslationTab: View {
    @ObservedObject var settings: AppSettings
    @State private var selection: UUID?

    private static let targets: [(String, String?)] = [
        (String(localized: "自动（中文 → 英文，其他 → 简体中文）"), nil), ("简体中文", "zh-Hans"), ("English", "en"),
        ("日本語", "ja"), ("한국어", "ko"), ("繁體中文", "zh-Hant"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("默认翻译成", selection: $settings.targetLanguageOverride) {
                ForEach(Self.targets, id: \.1) { Text($0.0).tag($0.1) }
            }
            .fixedSize()
            Text("查单词时显示的是「词典」App 排在第一位的词典。想看英汉释义，打开「词典」App → 设置，把「简体中文-英文」拖到最上面。")
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            services
        }
    }

    private var services: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 6) {
                List(selection: $selection) {
                    ForEach($settings.translationServices) { $service in
                        HStack(spacing: 8) {
                            Toggle("", isOn: $service.enabled).labelsHidden()
                            let pk = settings.provider(service.providerID)?.kind
                            Image(systemName: ServiceStyle.icon(service.kind, pk)).foregroundStyle(ServiceStyle.tint(service.kind, pk)).frame(width: 16)
                            Text(service.name)
                            Spacer()
                        }
                        .tag(service.id)
                    }
                    .onMove { settings.translationServices.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(width: 240)
                HStack {
                    Menu {
                        if AppleTranslationEngine.isAvailable {
                            Button("系统翻译（离线）") { add(TranslationServiceConfig(kind: .apple, name: String(localized: "系统翻译"))) }
                        }
                        Button("Google 翻译（免 key）") { add(TranslationServiceConfig(kind: .google, name: String(localized: "Google 翻译"))) }
                        Button("AI 翻译") {
                            let c = settings.modelChoices.first
                            add(TranslationServiceConfig(kind: .ai, name: c.map { settings.provider($0.providerID)?.name ?? "AI" } ?? String(localized: "AI 翻译"),
                                                         model: c?.model, providerID: c?.providerID))
                        }
                    } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton).fixedSize()
                    Button { remove() } label: { Image(systemName: "minus") }
                        .buttonStyle(.borderless).disabled(selection == nil)
                    Spacer()
                    Text("拖动排序").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let i = settings.translationServices.firstIndex(where: { $0.id == selection }) {
                ServiceEditor(service: $settings.translationServices[i], settings: settings)
            } else {
                Text("选中左边的服务进行设置").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if selection == nil { selection = settings.translationServices.first?.id } }
    }

    private func add(_ c: TranslationServiceConfig) {
        settings.translationServices.append(c)
        selection = c.id
    }

    private func remove() {
        guard let id = selection else { return }
        settings.translationServices.removeAll { $0.id == id }
        selection = settings.translationServices.first?.id
    }
}

private struct ServiceEditor: View {
    @Binding var service: TranslationServiceConfig
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            TextField("名称", text: $service.name)
            switch service.kind {
            case .apple:
                Text("离线、免费。第一次用某对语言时，到 系统设置 → 通用 → 语言与地区 → 翻译语言 里下载语言包。")
                    .font(.callout).foregroundStyle(.secondary)
            case .google:
                Text("免费、不用 key，速度快；单个词会附带词典。用的是 Google 翻译网页版的接口，不是官方开放接口，偶尔会限流。")
                    .font(.callout).foregroundStyle(.secondary)
            default:
                Picker("模型", selection: modelRef) {
                    ForEach(settings.modelChoices, id: \.self) { c in
                        Text(c.title(in: settings.aiProviders)).tag(Optional(c))
                    }
                    if let cur = modelRef.wrappedValue, !settings.modelChoices.contains(cur) {
                        Text(cur.title(in: settings.aiProviders) + String(localized: "（不可用）")).tag(Optional(cur))
                    }
                }
                Text("AI 服务、key、模型列表在设置 → AI 里管理。Claude 订阅建议用 haiku：快、省额度。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var modelRef: Binding<AIModelRef?> {
        Binding(get: { service.providerID.map { AIModelRef(providerID: $0, model: service.model ?? "") } },
                set: { service.providerID = $0?.providerID; service.model = $0?.model })
    }
}
