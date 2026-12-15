import Testing
import Foundation
@testable import Knot

private struct FailingEngine: TranslationEngine {
    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: TranslationError.service("boom")) }
    }
}

private struct NoPackEngine: TranslationEngine {
    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: TranslationError.languagePackNotInstalled("en → zh")) }
    }
}

private struct FixedEngine: TranslationEngine {
    var reply: String
    var delay: Duration = .zero
    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        let reply = reply, delay = delay
        return .single {
            try await Task.sleep(for: delay)
            return "\(reply):\(text)"
        }
    }
}

@MainActor
struct TranslationViewModelTests {
    private func config(_ name: String) -> TranslationServiceConfig {
        TranslationServiceConfig(kind: .openAICompatible, name: name)
    }

    private func waitUntilSettled(_ vm: TranslationViewModel) async {
        for _ in 0..<200 {
            if vm.results.allSatisfy({ $0.state != .loading }) { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func oneFailingEngineDoesNotBlockOthers() async {
        let vm = TranslationViewModel(engines: [(config("A"), FailingEngine()), (config("B"), FixedEngine(reply: "好"))])
        vm.source = "hello world"
        vm.run()
        await waitUntilSettled(vm)
        #expect(vm.results.map(\.name) == ["A", "B"])
        if case .failed(let msg) = vm.results[0].state { #expect(msg.contains("boom")) } else { Issue.record("A should fail") }
        #expect(vm.results[1].state == .done)
        #expect(vm.results[1].text == "好:hello world")
    }

    /// 系统翻译缺语言包：卡片要知道，好显示「下载」按钮；别的错误不显示
    @Test func missingLanguagePackIsFlagged() async {
        let vm = TranslationViewModel(engines: [(config("A"), NoPackEngine()), (config("B"), FailingEngine())])
        vm.source = "hello world"
        vm.run()
        await waitUntilSettled(vm)
        #expect(vm.results[0].needsLanguagePack)
        #expect(!vm.results[1].needsLanguagePack)
    }

    @Test func rerunCancelsPreviousStreams() async throws {
        let vm = TranslationViewModel(engines: [(config("A"), FixedEngine(reply: "X", delay: .milliseconds(200)))])
        vm.source = "first"
        vm.run()
        try await Task.sleep(for: .milliseconds(20))
        vm.source = "second"
        vm.run()
        await waitUntilSettled(vm)
        try await Task.sleep(for: .milliseconds(300))
        #expect(vm.results[0].text == "X:second")
    }

    @Test func blankSourceProducesNoRequests() {
        let vm = TranslationViewModel(engines: [(config("A"), FixedEngine(reply: "X"))])
        vm.source = "   "
        vm.run()
        #expect(vm.results.isEmpty)
    }
}

@MainActor
struct TranslationLookTests {
    /// 结果卡要知道是哪种服务，才能画对应的图标
    @Test func resultsCarryServiceKind() {
        let vm = TranslationViewModel(engines: [(TranslationServiceConfig(kind: .claudeCLI, name: "Claude"), FixedEngine(reply: "x")),
                                                (TranslationServiceConfig(kind: .apple, name: "系统翻译"), FixedEngine(reply: "y"))])
        vm.source = "hello world"
        vm.run()
        #expect(vm.results.map(\.kind) == [.claudeCLI, .apple])
        vm.cancel()
    }

    @Test func serviceIcons() {
        #expect(ServiceStyle.icon(.apple) == "apple.logo")
        #expect(ServiceStyle.icon(.ai, .claudeSubscription) == "sparkles")
        #expect(ServiceStyle.icon(.ai, .deepseek) != ServiceStyle.icon(.ai, .openAI))
        let all = AIProvider.Kind.allCases.map { ServiceStyle.icon($0) }
        #expect(Set(all).count == all.count)
    }

    @Test func languageNames() {
        #expect(ServiceStyle.languageName(Locale.Language(identifier: "zh-Hans")) == "简体中文")
        #expect(ServiceStyle.languageName(Locale.Language(identifier: "zh-Hant")) == "繁体中文")
        #expect(ServiceStyle.languageName(Locale.Language(identifier: "en")) == "英语")
        #expect(ServiceStyle.languageName(nil) == "自动检测")
    }
}
