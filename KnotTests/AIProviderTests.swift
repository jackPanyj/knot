import Testing
import Foundation
@testable import Knot

struct AIProviderDefaultsTests {
    @Test func kindDefaults() {
        #expect(AIProvider.Kind.openAI.defaultBaseURL == "https://api.openai.com/v1")
        #expect(AIProvider.Kind.deepseek.defaultBaseURL == "https://api.deepseek.com/v1")
        #expect(AIProvider.Kind.ollama.defaultBaseURL == "http://localhost:11434/v1")
        #expect(AIProvider.Kind.claudeSubscription.needsKey == false)
        #expect(AIProvider.Kind.ollama.needsKey == false)
        #expect(AIProvider.Kind.anthropic.needsKey)
        #expect(AIProvider.Kind.claudeSubscription.defaultModels == ["haiku", "sonnet", "opus"])
        #expect(AIProvider.make(.deepseek).name == "DeepSeek")
        #expect(AIProvider.make(.deepseek).baseURL == "https://api.deepseek.com/v1")
    }
}

@MainActor
struct AIProviderMigrationTests {
    private func fresh() -> UserDefaults { UserDefaults(suiteName: "jt-ai-\(UUID().uuidString)")! }

    @Test func freshInstallHasClaudeSubscription() {
        let s = AppSettings(defaults: fresh())
        #expect(s.aiProviders.map(\.kind) == [.claudeSubscription])
        #expect(s.translationServices.map(\.kind) == [.apple, .google, .ai])
        let ai = s.translationServices[2]
        #expect(ai.providerID == s.aiProviders[0].id)
        #expect(ai.model == "haiku")
        #expect(s.quickAIModel == AIModelRef(providerID: s.aiProviders[0].id, model: "sonnet"))
    }

    /// 老的「每个翻译服务自带 key/地址」迁成 AI 服务 + AI 翻译；沿用 UUID，钥匙串里的 key 不用搬
    @Test func legacyServicesBecomeProviders() throws {
        let d = fresh()
        let claude = TranslationServiceConfig(kind: .claudeCLI, name: "Claude 订阅", model: "sonnet", binaryPath: "/x/claude")
        var oai = TranslationServiceConfig(kind: .openAICompatible, name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat")
        oai.enabled = false
        let ant = TranslationServiceConfig(kind: .anthropic, name: "Claude API", model: "claude-haiku-5-5")
        let old = [TranslationServiceConfig(kind: .apple, name: "系统翻译"), claude, oai, ant]
        d.set(try JSONEncoder().encode(old), forKey: "translationServices")
        d.set(true, forKey: "migratedGoogleTranslate")

        let s = AppSettings(defaults: d)
        #expect(s.aiProviders.map(\.id) == [claude.id, oai.id, ant.id])
        #expect(s.aiProviders.map(\.kind) == [.claudeSubscription, .openAICompatible, .anthropic])
        #expect(s.aiProviders[0].binaryPath == "/x/claude")
        #expect(s.aiProviders[1].baseURL == "https://api.deepseek.com/v1")
        #expect(s.aiProviders[1].models == ["deepseek-chat"])
        #expect(s.translationServices.map(\.kind) == [.apple, .ai, .ai, .ai])
        #expect(s.translationServices.map(\.providerID) == [nil, claude.id, oai.id, ant.id])
        #expect(s.translationServices.map(\.model) == [nil, "sonnet", "deepseek-chat", "claude-haiku-5-5"])
        #expect(s.translationServices.map(\.enabled) == [true, true, false, true])
        #expect(s.translationServices[2].name == "DeepSeek")

        // 只迁一次：再打开设置不变
        let again = AppSettings(defaults: d)
        #expect(again.aiProviders.map(\.id) == s.aiProviders.map(\.id))
        #expect(again.translationServices.map(\.kind) == [.apple, .ai, .ai, .ai])
    }

    @Test func modelChoicesListEveryEnabledProviderModel() {
        let s = AppSettings(defaults: fresh())
        var p = AIProvider.make(.deepseek)
        p.models = ["deepseek-chat", "deepseek-reasoner"]
        s.aiProviders.append(p)
        var off = AIProvider.make(.openAI)
        off.enabled = false
        off.models = ["gpt-x"]
        s.aiProviders.append(off)
        #expect(s.modelChoices.map(\.model) == ["haiku", "sonnet", "opus", "deepseek-chat", "deepseek-reasoner"])
        #expect(s.provider(s.modelChoices[3].providerID)?.name == "DeepSeek")
    }
}
