import Testing
import Foundation
@testable import Knot

@MainActor
struct AIInstructionsTests {
    @Test func defaultsAndPersistence() {
        let d = UserDefaults(suiteName: "jt-ins-\(UUID().uuidString)")!
        let s = AppSettings(defaults: d)
        #expect(s.aiInstructions == "始终使用中文回复。")
        #expect(s.aiIncludeClaudeMD == false)
        s.aiInstructions = "回答要简短"
        s.aiIncludeClaudeMD = true
        let again = AppSettings(defaults: d)
        #expect(again.aiInstructions == "回答要简短")
        #expect(again.aiIncludeClaudeMD)
    }

    @Test func promptCarriesUserRules() {
        let p = QuickAIState.systemPrompt(instructions: "始终使用中文回复。", claudeMD: nil)
        #expect(p.contains("始终使用中文回复。"))
        #expect(p.contains("launcher"))
        #expect(!p.contains("CLAUDE.md"))
    }

    @Test func claudeMDIncludedOnlyWhenGiven() {
        let p = QuickAIState.systemPrompt(instructions: "", claudeMD: "# 全局指令\n- 用中文")
        #expect(p.contains("# 全局指令"))
        #expect(QuickAIState.systemPrompt(instructions: "  ", claudeMD: nil) == QuickAIState.systemPrompt(instructions: "", claudeMD: nil))
    }
}
