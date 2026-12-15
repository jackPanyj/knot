import AppKit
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
        Form {
            Section("翻译") {
                Picker("默认翻译成", selection: $settings.targetLanguageOverride) {
                    ForEach(Self.targets, id: \.1) { Text($0.0).tag($0.1) }
                }
                Text("查单词时显示「词典」App 排在第一位的词典。想看英汉释义：打开「词典」App → 设置，把「简体中文-英文」拖到最上面。")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            Section {
                ForEach($settings.translationServices) { $service in
                    let pk = settings.provider(service.providerID)?.kind
                    ServiceListRow(icon: ServiceStyle.icon(service.kind, pk), tint: ServiceStyle.tint(service.kind, pk), name: service.name,
                                   subtitle: subtitle(service), enabled: $service.enabled, selected: service.id == selection) { selection = service.id }
                }
                .onMove { settings.translationServices.move(fromOffsets: $0, toOffset: $1) }
                Menu("添加服务…") {
                    if AppleTranslationEngine.isAvailable {
                        Button("系统翻译（离线）") { add(TranslationServiceConfig(kind: .apple, name: String(localized: "系统翻译"))) }
                    }
                    Button("Google 翻译（免 key）") { add(TranslationServiceConfig(kind: .google, name: String(localized: "Google 翻译"))) }
                    Button("AI 翻译") {
                        let c = settings.modelChoices.first
                        add(TranslationServiceConfig(kind: .ai, name: c.map { settings.provider($0.providerID)?.name ?? "AI" } ?? String(localized: "AI 翻译"),
                                                     model: c?.model, providerID: c?.providerID))
                    }
                }
                .menuStyle(.borderlessButton).fixedSize()
            } header: {
                Text("翻译服务")
            } footer: {
                Text("开着的服务同时翻译，结果按这里的顺序排，拖动可以调整。").font(.caption).foregroundStyle(.secondary)
            }
            if let i = settings.translationServices.firstIndex(where: { $0.id == selection }) {
                Section(settings.translationServices[i].name) {
                    ServiceEditor(service: $settings.translationServices[i], settings: settings, remove: remove)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { if selection == nil { selection = settings.translationServices.first?.id } }
    }

    private func subtitle(_ s: TranslationServiceConfig) -> String? {
        switch s.kind {
        case .apple: String(localized: "离线、免费")
        case .google: String(localized: "免 key")
        default: s.model.map { (settings.provider(s.providerID)?.name ?? "AI") + " · " + $0 }
        }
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
    var remove: () -> Void

    var body: some View {
        Group {
            TextField("名称", text: $service.name)
            switch service.kind {
            case .apple:
                Text("离线、免费。每一对语言第一次用之前，要先下载语言包。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if #available(macOS 15, *) {
                        Button("下载中英语言包…") {
                            LanguagePackWindow.present(source: Locale.Language(identifier: "zh-Hans"), target: Locale.Language(identifier: "en")) {}
                        }
                    }
                    Button("在系统设置里管理…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!)
                    }
                    Spacer()
                    deleteButton
                }
            case .google:
                Text("免费、不用 key，速度快；单个词会附带词典。用的是 Google 翻译网页版的接口，不是官方开放接口，偶尔会限流。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack { Spacer(); deleteButton }
            default:
                Picker("模型", selection: modelRef) {
                    ForEach(settings.modelChoices, id: \.self) { c in
                        Text(c.title(in: settings.aiProviders)).tag(Optional(c))
                    }
                    if let cur = modelRef.wrappedValue, !settings.modelChoices.contains(cur) {
                        Text(cur.title(in: settings.aiProviders) + String(localized: "（不可用）")).tag(Optional(cur))
                    }
                }
                Text("AI 服务、key、模型列表在 设置 → AI 里管理。Claude 订阅建议用 haiku：快、省额度。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack { Spacer(); deleteButton }
            }
        }
    }

    private var deleteButton: some View {
        Button("删除这个服务", role: .destructive, action: remove).buttonStyle(.borderless).foregroundStyle(.red)
    }

    private var modelRef: Binding<AIModelRef?> {
        Binding(get: { service.providerID.map { AIModelRef(providerID: $0, model: service.model ?? "") } },
                set: { service.providerID = $0?.providerID; service.model = $0?.model })
    }
}
