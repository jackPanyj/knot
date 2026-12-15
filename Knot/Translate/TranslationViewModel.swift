import Foundation

struct ServiceResult: Identifiable, Equatable {
    enum State: Equatable { case loading, done, failed(String) }
    let id: UUID
    let name: String
    var text: String
    var state: State
    var kind: TranslationServiceConfig.Kind = .openAICompatible
    /// AI 翻译用的是哪种服务（决定卡片图标）
    var providerKind: AIProvider.Kind?
    /// 系统翻译缺语言包：卡片上给「下载语言包」按钮
    var needsLanguagePack = false
}

/// 翻译窗口的数据：一份原文，同时发给所有开着的服务，各自独立出结果
@MainActor
final class TranslationViewModel: ObservableObject {
    @Published var source = ""
    var providerKinds: [UUID: AIProvider.Kind] = [:]
    @Published var results: [ServiceResult] = []
    @Published var dictionary: DictionaryEntry?
    /// nil = 自动（中文 → 英文，其他 → 简体中文）
    @Published var targetOverride: Locale.Language?
    @Published private(set) var detected: Locale.Language?
    @Published private(set) var target: Locale.Language?
    @Published var pinned = false

    var engines: [(TranslationServiceConfig, TranslationEngine)]
    private var tasks: [Task<Void, Never>] = []
    private var generation = 0

    init(engines: [(TranslationServiceConfig, TranslationEngine)]) {
        self.engines = engines
    }

    func cancel() {
        tasks.forEach { $0.cancel() }
        tasks = []
        generation += 1
    }

    func run() {
        cancel()
        let gen = generation
        let text = source
        guard LanguageRouter.isTranslatable(text) else {
            results = []
            dictionary = nil
            return
        }
        let src = LanguageRouter.detect(text)
        let dst = LanguageRouter.target(for: src, override: targetOverride)
        detected = src
        target = dst
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        dictionary = LanguageRouter.isSingleEnglishWord(trimmed) ? DictionaryLookup.define(trimmed) : nil
        results = engines.map { ServiceResult(id: $0.0.id, name: $0.0.name, text: "", state: .loading, kind: $0.0.kind,
                                              providerKind: providerKinds[$0.0.providerID ?? $0.0.id]) }
        for (index, (_, engine)) in engines.enumerated() {
            tasks.append(Task { [weak self] in
                do {
                    for try await partial in engine.translate(text, from: src, to: dst) {
                        guard let self, self.generation == gen else { return }
                        self.results[index].text = partial
                    }
                    guard let self, self.generation == gen else { return }
                    self.results[index].state = .done
                } catch {
                    guard let self, self.generation == gen, !(error is CancellationError) else { return }
                    self.results[index].state = .failed(Self.message(error))
                    if case TranslationError.languagePackNotInstalled? = error as? TranslationError { self.results[index].needsLanguagePack = true }
                }
            })
        }
    }

    static func message(_ error: Error) -> String {
        if let e = error as? TranslationError { return e.description }
        return error.localizedDescription
    }
}
