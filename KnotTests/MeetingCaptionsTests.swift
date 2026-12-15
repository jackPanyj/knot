import Testing
import Foundation
@testable import Knot

@MainActor
struct MeetingCaptionsModelTests {
    /// 还在说的半句只显示英文；说完一句才进列表，等翻译
    @Test func partialThenFinal() {
        let m = CaptionsModel()
        #expect(m.apply("Hello every", isFinal: false) == nil)
        #expect(m.partial == "Hello every")
        #expect(m.lines.isEmpty)
        let id = m.apply("Hello everyone.", isFinal: true)
        #expect(id != nil)
        #expect(m.partial.isEmpty)
        #expect(m.lines.map(\.english) == ["Hello everyone."])
        #expect(m.lines[0].chinese == nil)
        m.setTranslation(id!, "大家好。")
        #expect(m.lines[0].chinese == "大家好。")
    }

    /// 只留最近几句，旧的翻译回来也不出错
    @Test func keepsRecentLines() {
        let m = CaptionsModel(maxLines: 2)
        let first = m.apply("One.", isFinal: true)!
        _ = m.apply("Two.", isFinal: true)
        _ = m.apply("Three.", isFinal: true)
        #expect(m.lines.map(\.english) == ["Two.", "Three."])
        m.setTranslation(first, "一。")
        #expect(m.lines.allSatisfy { $0.chinese == nil })
    }

    /// 空白的结果不算一句
    @Test func ignoresBlankFinal() {
        let m = CaptionsModel()
        #expect(m.apply("   ", isFinal: true) == nil)
        #expect(m.lines.isEmpty)
    }

    @Test func launcherFindsCommand() {
        for q in ["会议字幕", "字幕", "captions", "同传"] {
            #expect(ToolCommands.all.contains { $0.id == ToolCommands.meetingCaptions.id && AppEntry.bestScore(query: q, keys: $0.keys) != nil }, "\(q)")
        }
    }
}
