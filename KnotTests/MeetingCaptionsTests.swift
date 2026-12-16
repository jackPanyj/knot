import Testing
import Foundation
import AVFoundation
@testable import Knot

@MainActor
struct MeetingCaptionsModelTests {
    /// 还在说的半句只显示英文；说完一句才进列表，等翻译
    @Test func partialThenFinal() {
        let m = CaptionsModel()
        #expect(m.apply("Hello every", isFinal: false).isEmpty)
        #expect(m.partial == "Hello every")
        #expect(m.lines.isEmpty)
        let ids = m.apply("Hello everyone.", isFinal: true)
        #expect(ids.count == 1)
        let id = ids.first
        #expect(m.partial.isEmpty)
        #expect(m.lines.map(\.original) == ["Hello everyone."])
        #expect(m.lines[0].translated == nil)
        m.setTranslation(id!, "大家好。")
        #expect(m.lines[0].translated == "大家好。")
    }

    /// 只留最近几句，旧的翻译回来也不出错
    @Test func keepsRecentLines() {
        let m = CaptionsModel(maxLines: 2)
        let first = m.apply("One.", isFinal: true)[0]
        _ = m.apply("Two.", isFinal: true)
        _ = m.apply("Three.", isFinal: true)
        #expect(m.lines.map(\.original) == ["Two.", "Three."])
        m.setTranslation(first, "一。")
        #expect(m.lines.allSatisfy { $0.translated == nil })
    }

    /// 空白的结果不算一句
    @Test func ignoresBlankFinal() {
        let m = CaptionsModel()
        #expect(m.apply("   ", isFinal: true).isEmpty)
        #expect(m.lines.isEmpty)
    }

    @Test func launcherFindsCommand() {
        for q in ["会议字幕", "字幕", "captions", "同传"] {
            #expect(ToolCommands.all.contains { $0.id == ToolCommands.meetingCaptions.id && AppEntry.bestScore(query: q, keys: $0.keys) != nil }, "\(q)")
        }
    }
}

struct SimplifiedOutputTests {
    /// 系统翻译偶尔繁简混排：目标是简体就统一转成简体
    @Test func convertsMixedTraditional() {
        let out = AppleTranslationEngine.normalize("這不是真正的对话。", to: Locale.Language(identifier: "zh-Hans"))
        #expect(out == "这不是真正的对话。")
    }

    @Test func leavesTraditionalTargetAlone() {
        let out = AppleTranslationEngine.normalize("這不是真正的對話。", to: Locale.Language(identifier: "zh-Hant"))
        #expect(out == "這不是真正的對話。")
    }
}

@MainActor
struct CaptionsHistoryTests {
    /// 默认留得够多，能往回翻
    @Test func keepsLongHistoryByDefault() {
        let m = CaptionsModel()
        for i in 0..<40 { m.apply("Line \(i).", isFinal: true) }
        #expect(m.lines.count >= 30)
        #expect(m.lines.last?.original == "Line 39.")
    }
}

struct CaptionDirectionTests {
    @Test func englishToChinese() {
        let d = CaptionDirection.enToZh
        #expect(d.speechLocale.identifier == "en_US")
        #expect(d.source.languageCode == .english)
        #expect(d.target.languageCode == .chinese)
        #expect(d.target.script == .hanSimplified)
    }

    @Test func chineseToEnglish() {
        let d = CaptionDirection.zhToEn
        #expect(d.speechLocale.identifier == "zh_CN")
        #expect(d.source.languageCode == .chinese)
        #expect(d.target.languageCode == .english)
        #expect(d.toggled == .enToZh)
        #expect(CaptionDirection.enToZh.toggled == .zhToEn)
        #expect(CaptionDirection.allCases == [.enToZh, .zhToEn])   // 只有两档，没有自动
    }

    /// 上次选的方向记住，默认英译中
    @Test @MainActor func rememberedInSettings() {
        let suite = "knot-captions-\(UUID().uuidString)"
        let a = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        #expect(a.captionDirection == .enToZh)
        a.captionDirection = .zhToEn
        let b = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        #expect(b.captionDirection == .zhToEn)
    }

    /// 换方向时清掉旧字幕，免得中英两种混在一起
    @Test @MainActor func switchingClearsLines() {
        let m = CaptionsModel()
        _ = m.apply("Hello.", isFinal: true)
        m.direction = .zhToEn
        #expect(m.lines.isEmpty)
        #expect(m.direction == .zhToEn)
    }
}

struct ResizeGeometryTests {
    let size = CGSize(width: 400, height: 200)

    @Test func detectsEdgesAndCorners() {
        #expect(ResizeGeometry.edge(at: CGPoint(x: 2, y: 100), in: size) == .left)
        #expect(ResizeGeometry.edge(at: CGPoint(x: 398, y: 100), in: size) == .right)
        #expect(ResizeGeometry.edge(at: CGPoint(x: 200, y: 2), in: size) == .bottom)
        #expect(ResizeGeometry.edge(at: CGPoint(x: 200, y: 198), in: size) == .top)
        #expect(ResizeGeometry.edge(at: CGPoint(x: 396, y: 4), in: size) == [.right, .bottom])
        #expect(ResizeGeometry.edge(at: CGPoint(x: 4, y: 196), in: size) == [.left, .top])
        #expect(ResizeGeometry.edge(at: CGPoint(x: 200, y: 100), in: size).isEmpty)
    }

    @Test func dragRightAndBottomEdges() {
        let f = CGRect(x: 100, y: 100, width: 400, height: 200)
        // 拖右下角往右下 50：宽 +50，高 +50，底边往下（y 变小）
        let r = ResizeGeometry.resized(f, edge: [.right, .bottom], by: CGVector(dx: 50, dy: -50), min: CGSize(width: 100, height: 100))
        #expect(r == CGRect(x: 100, y: 50, width: 450, height: 250))
    }

    @Test func dragLeftAndTopEdges() {
        let f = CGRect(x: 100, y: 100, width: 400, height: 200)
        let r = ResizeGeometry.resized(f, edge: [.left, .top], by: CGVector(dx: -30, dy: 20), min: CGSize(width: 100, height: 100))
        #expect(r == CGRect(x: 70, y: 100, width: 430, height: 220))
    }

    /// 缩到最小就停住，对边不跟着跑
    @Test func clampsToMinimumKeepingOppositeEdge() {
        let f = CGRect(x: 100, y: 100, width: 400, height: 200)
        let r = ResizeGeometry.resized(f, edge: [.left, .bottom], by: CGVector(dx: 1000, dy: 1000), min: CGSize(width: 150, height: 120))
        #expect(r == CGRect(x: 350, y: 180, width: 150, height: 120))
    }
}

struct WindowDragMathTests {
    /// 拖动时窗口跟着鼠标走同样的距离
    @Test func movesByMouseDelta() {
        let o = WindowDragger.origin(start: CGPoint(x: 100, y: 200), mouseStart: CGPoint(x: 500, y: 500), mouseNow: CGPoint(x: 530, y: 480))
        #expect(o == CGPoint(x: 130, y: 180))
    }
}

struct CaptionSplitterTests {
    /// 中文一大段：按句号问号拆成句子
    @Test func splitsChineseSentences() {
        let parts = CaptionSplitter.split("你觉得难找吗？我觉得还可以。那就先看视频吧", maxLength: 40)
        #expect(parts == ["你觉得难找吗？", "我觉得还可以。", "那就先看视频吧"])
    }

    /// 一句太长：在逗号处切开
    @Test func longSentenceBreaksAtComma() {
        let s = "如果能问出这个问题，那说明他找不着说明你颜值一般那肯定难找呀，现在不像是经济好的时候很多人可能真的就是江浙沪吧"
        let parts = CaptionSplitter.split(s, maxLength: 40)
        #expect(parts.count >= 2)
        #expect(parts.allSatisfy { $0.count <= 40 })
        #expect(parts.joined() == s)
    }

    /// 没有标点的长串：按长度硬切，不丢字
    @Test func hardCutsWithoutPunctuation() {
        let s = String(repeating: "微博热搜", count: 25)
        let parts = CaptionSplitter.split(s, maxLength: 40)
        #expect(parts.allSatisfy { $0.count <= 40 })
        #expect(parts.joined() == s)
    }

    /// 英文整句照旧一行
    @Test func englishSentenceStays() {
        #expect(CaptionSplitter.split("Let's review the release plan for next week.", maxLength: 160) == ["Let's review the release plan for next week."])
    }

    @Test @MainActor func modelAddsOneLinePerSentence() {
        let m = CaptionsModel()
        m.direction = .zhToEn
        let ids = m.apply("你觉得难找吗？我觉得还可以。", isFinal: true)
        #expect(ids.count == 2)
        #expect(m.lines.map(\.original) == ["你觉得难找吗？", "我觉得还可以。"])
    }
}

@MainActor
struct EarlyCommitTests {
    /// 还没说完的这段里已经有完整的一句：先定下来，剩下的继续当半句
    @Test func commitsFinishedSentencesFromPartial() {
        let m = CaptionsModel()
        m.direction = .zhToEn
        #expect(m.apply("你好吗？我很", isFinal: false).count == 1)
        #expect(m.lines.map(\.original) == ["你好吗？"])
        #expect(m.partial == "我很")
        #expect(m.apply("你好吗？我很好。他", isFinal: false).count == 1)
        #expect(m.lines.map(\.original) == ["你好吗？", "我很好。"])
        #expect(m.partial == "他")
        // 整段结束：只补上还没定下来的部分
        #expect(m.apply("你好吗？我很好。他也好。", isFinal: true).count == 1)
        #expect(m.lines.map(\.original) == ["你好吗？", "我很好。", "他也好。"])
        #expect(m.partial.isEmpty)
    }

    /// 识别过程中前面的字被改了：按已定下来的字数跳过，不重复
    @Test func revisedPrefixIsNotRepeated() {
        let m = CaptionsModel()
        m.direction = .zhToEn
        m.apply("你好嗎？我", isFinal: false)
        m.apply("你好吗？我很好。", isFinal: true)
        #expect(m.lines.map(\.original) == ["你好嗎？", "我很好。"])
    }

    /// 一直不停顿、没有标点：攒够长度也先定下来
    @Test func commitsLongRunWithoutPunctuation() {
        let m = CaptionsModel()
        m.direction = .zhToEn
        let run = String(repeating: "微博热搜", count: 12)   // 48 字
        let ids = m.apply(run, isFinal: false)
        #expect(ids.count == 1)
        #expect(m.lines[0].original.count == 30)
        #expect(m.partial.count == 18)
    }

    /// 下一段从头开始算
    @Test func nextSegmentStartsFresh() {
        let m = CaptionsModel()
        m.direction = .zhToEn
        m.apply("第一段。", isFinal: true)
        m.apply("第二段。还", isFinal: false)
        #expect(m.lines.map(\.original) == ["第一段。", "第二段。"])
        #expect(m.partial == "还")
    }
}

@MainActor
struct SpeakerTests {
    /// 我说的话：语言和对方相反（对方说英文，我说中文翻成英文）
    @Test func myDirectionIsOpposite() {
        #expect(CaptionsModel.Speaker.me.direction(for: .enToZh) == .zhToEn)
        #expect(CaptionsModel.Speaker.them.direction(for: .enToZh) == .enToZh)
    }

    /// 两个人的半句各管各的，字幕行带上是谁说的
    @Test func separatePartialsAndLabeledLines() {
        let m = CaptionsModel()   // 对方英文、我中文
        m.apply("Hello every", isFinal: false, speaker: .them)
        m.apply("我们先", isFinal: false, speaker: .me)
        #expect(m.partial(.them) == "Hello every")
        #expect(m.partial(.me) == "我们先")
        m.apply("我们先看一下。", isFinal: true, speaker: .me)
        #expect(m.partial(.me).isEmpty)
        #expect(m.partial(.them) == "Hello every")
        #expect(m.lines.map(\.speaker) == [.me])
        m.apply("Hello everyone.", isFinal: true, speaker: .them)
        #expect(m.lines.map(\.speaker) == [.me, .them])
    }

    /// 我这边按中文的长度拆（对方英文时）
    @Test func myLinesUseMyLanguageLength() {
        let m = CaptionsModel()
        let ids = m.apply(String(repeating: "微博热搜", count: 12), isFinal: false, speaker: .me)
        #expect(ids.count == 1)
        #expect(m.lines[0].original.count == 30)
    }

    /// 换方向两边都清
    @Test func switchingClearsBoth() {
        let m = CaptionsModel()
        m.apply("我们", isFinal: false, speaker: .me)
        m.apply("Hi", isFinal: false, speaker: .them)
        m.direction = .zhToEn
        #expect(m.partial(.me).isEmpty && m.partial(.them).isEmpty)
    }
}


struct MixedSegmentSplitTests {
    /// 同一段里英文句子和中文句子：各按自己的长度切，英文那句不被 30 字切断
    @Test func eachSentenceUsesItsOwnLength() {
        let s = "Let's review the release plan for next week, okay? 大家早上好，我们来看一下下周的发布计划截止日期是星期五。"
        let parts = CaptionSplitter.split(s) { CaptionDirection.looksChinese($0) ? 30 : 160 }
        #expect(parts.first == "Let's review the release plan for next week, okay?")
        #expect(parts.dropFirst().allSatisfy { $0.count <= 30 })
    }
}

struct TypewriterTests {
    /// 接着往后说：从已显示的地方往后一个字一个字补
    @Test func extendsFromShownPrefix() {
        #expect(Typewriter.start(shown: "Hello ev", target: "Hello everyone") == 8)
    }

    /// 前面被改了（识别修正）：从改动的地方往后打
    @Test func retypesFromRevision() {
        #expect(Typewriter.start(shown: "Hello ever", target: "Hello, Everett") == 5)
    }

    /// 换了一句：从头打
    @Test func newSentenceTypesFromStart() {
        #expect(Typewriter.start(shown: "and then answer", target: "So what") == 0)
    }

    /// 一次来很多字：每步多打几个，整段 0.3 秒内打完
    @Test func stepSizeKeepsUp() {
        #expect(Typewriter.step(remaining: 5) == 1)
        #expect(Typewriter.step(remaining: 60) > 1)
    }
}

struct CutPolicyTests {
    /// 太短不切
    @Test func shortDraftNeverCut() {
        #expect(!CutPolicy.shouldCut(text: "你好", held: 10, quiet: 2, stalled: 2))
        #expect(!CutPolicy.shouldCut(text: "Hi there", held: 10, quiet: 2, stalled: 2))
    }

    /// 够长且有短暂安静：切在停顿处
    @Test func cutsOnPauseWhenLong() {
        let zh = String(repeating: "微博热搜", count: 7)   // 28 字
        #expect(CutPolicy.shouldCut(text: zh, held: 3, quiet: 0.35, stalled: 0))
        #expect(!CutPolicy.shouldCut(text: zh, held: 3, quiet: 0.1, stalled: 0))
        let en = "so many learners get stuck in this exhausting loop where they hear"
        #expect(CutPolicy.shouldCut(text: en, held: 3, quiet: 0.35, stalled: 0))
    }

    /// 说了很久还没停：停顿要求放宽
    @Test func longHeldNeedsShorterPause() {
        let zh = String(repeating: "微博热搜", count: 7)
        #expect(CutPolicy.shouldCut(text: zh, held: 9, quiet: 0.16, stalled: 0))
    }

    /// 文字一阵子没变（卡住了）：也切
    @Test func cutsWhenStalled() {
        let zh = String(repeating: "微博热搜", count: 7)
        #expect(CutPolicy.shouldCut(text: zh, held: 3, quiet: 0, stalled: 1.3))
        #expect(CutPolicy.shouldCut(text: zh, held: 9, quiet: 0, stalled: 0.7))
        #expect(!CutPolicy.shouldCut(text: zh, held: 3, quiet: 0, stalled: 0.7))
    }
}

struct AudioLevelTests {
    /// 安静和说话的音量分得开
    @Test func rmsSeparatesSilenceFromSpeech() {
        let f = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let quiet = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1600)!
        quiet.frameLength = 1600
        let loud = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1600)!
        loud.frameLength = 1600
        for i in 0..<1600 { loud.floatChannelData![0][i] = sin(Float(i) * 0.2) * 0.3 }
        #expect(AudioLevel.rms(quiet) < AudioLevel.quietThreshold)
        #expect(AudioLevel.rms(loud) > AudioLevel.quietThreshold)
    }
}

struct EchoFilterTests {
    /// 麦克风收到的和对方刚说的大部分一样：是外放的回声
    @Test func overlappingTextIsEcho() {
        #expect(EchoFilter.isEcho("so many learners get stuck in this loop", recent: ["Mark, I think so many learners get stuck in this exhausting loop"]))
        #expect(EchoFilter.isEcho("我们先来看一下相关的视频", recent: ["那具体这个网友的条件怎么样呢？我们先来看一下相关的视频。"]))
    }

    /// 自己说的不一样的话：不是回声
    @Test func differentTextIsNotEcho() {
        #expect(!EchoFilter.isEcho("好的，我这边周五之前能做完", recent: ["Let's review the release plan for next week."]))
        #expect(!EchoFilter.isEcho("I agree with that", recent: []))
    }

    /// 很短的一两个字：只有完全一样才算
    @Test func shortTextNeedsExactMatch() {
        #expect(EchoFilter.isEcho("okay", recent: ["Okay."]))
        #expect(!EchoFilter.isEcho("嗯", recent: ["好的"]))
    }
}

struct MicPickerTests {
    let builtIn = MicPicker.Input(id: 1, builtIn: true, bluetooth: false)
    let airpods = MicPicker.Input(id: 2, builtIn: false, bluetooth: true)
    let usb = MicPicker.Input(id: 3, builtIn: false, bluetooth: false)

    /// 默认输入是蓝牙耳机：换成机身麦克风，免得耳机切到通话音质
    @Test func avoidsBluetoothDefault() {
        #expect(MicPicker.pick(defaultID: 2, inputs: [builtIn, airpods]) == 1)
    }

    /// 默认是 USB 麦克风或机身麦克风：照用
    @Test func keepsNonBluetoothDefault() {
        #expect(MicPicker.pick(defaultID: 3, inputs: [builtIn, airpods, usb]) == 3)
        #expect(MicPicker.pick(defaultID: 1, inputs: [builtIn, airpods]) == 1)
    }

    /// 只有蓝牙麦克风：只能用它
    @Test func bluetoothOnlyFallsBack() {
        #expect(MicPicker.pick(defaultID: 2, inputs: [airpods]) == 2)
    }
}

@MainActor
struct RemoveLineTests {
    @Test func removesLine() {
        let m = CaptionsModel()
        let ids = m.apply("Hello.", isFinal: true, speaker: .me)
        m.remove(ids)
        #expect(m.lines.isEmpty)
    }
}

struct LeadingPunctuationTests {
    /// 断句后留在下一行开头的逗号去掉
    @Test func stripsLeadingCommas() {
        #expect(CaptionSplitter.split("，所以说这个只是临时的", maxLength: 30) == ["所以说这个只是临时的"])
        #expect(CaptionSplitter.split(", so this is temporary", maxLength: 160) == ["so this is temporary"])
        #expect(CaptionSplitter.split("。", maxLength: 30).isEmpty)
    }
}

struct CaptionCorrectorTests {
    /// 发给 AI 的：前面几句当上下文，这批要改的句子编号，说明方向
    @Test func promptHasContextAndNumberedLines() {
        let p = CaptionCorrector.prompt(context: ["我们先看一下容量"], lines: ["现在扩开始", "但是也不是无线扩的"], direction: .zhToEn)
        #expect(p.contains("我们先看一下容量"))
        #expect(p.contains("1. 现在扩开始"))
        #expect(p.contains("2. 但是也不是无线扩的"))
        #expect(CaptionCorrector.system(direction: .zhToEn).contains("English"))
        #expect(CaptionCorrector.system(direction: .enToZh).contains("Simplified Chinese"))
    }

    /// AI 回的 JSON：允许包在 ``` 里、前后有多余的话
    @Test func parsesWrappedJSON() {
        let reply = """
        好的：
        ```json
        [{"i": 1, "fixed": "现在扩容开始", "translation": "Scaling starts now."},
         {"i": 2, "fixed": "但是也不是无限扩的", "translation": "But it can't scale infinitely."}]
        ```
        """
        let r = CaptionCorrector.parse(reply, count: 2)
        #expect(r.count == 2)
        #expect(r[0] == .init(fixed: "现在扩容开始", translation: "Scaling starts now."))
        #expect(r[1]?.fixed == "但是也不是无限扩的")
    }

    /// 坏掉的回复：什么都不改
    @Test func badReplyChangesNothing() {
        #expect(CaptionCorrector.parse("sorry, I can't", count: 2).isEmpty)
        #expect(CaptionCorrector.parse("[{\"i\": 5, \"fixed\": \"x\", \"translation\": \"y\"}]", count: 2).isEmpty)
    }

    /// 用哪个 AI：先用翻译里配的 AI 服务，没有就用启动器问 AI 的
    @Test @MainActor func picksTranslationAIThenQuickAI() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-corr-\(UUID().uuidString)")!)
        let p = AIProvider.make(.claudeSubscription)
        s.aiProviders = [p]
        s.translationServices = [TranslationServiceConfig(kind: .apple, name: "系统翻译")]
        s.quickAIModel = AIModelRef(providerID: p.id, model: "sonnet")
        #expect(CaptionCorrector.pick(settings: s)?.model == "sonnet")
        var ai = TranslationServiceConfig(kind: .ai, name: "AI 翻译")
        ai.providerID = p.id
        ai.model = "haiku"
        s.translationServices.append(ai)
        #expect(CaptionCorrector.pick(settings: s)?.model == "haiku")
        s.aiProviders = []
        #expect(CaptionCorrector.pick(settings: s) == nil)
    }
}

@MainActor
struct CorrectionModelTests {
    /// AI 改过的句子：原文换成改好的，译文换成 AI 的，标上 ✦
    @Test func appliesCorrection() {
        let m = CaptionsModel()
        m.direction = .zhToEn
        let id = m.apply("现在扩开始。", isFinal: true)[0]
        m.setTranslation(id, "Start the expansion now.")
        m.applyCorrection(id, fixed: "现在扩容开始。", translation: "Scaling starts now.")
        let l = m.line(id)!
        #expect(l.original == "现在扩容开始。")
        #expect(l.translated == "Scaling starts now.")
        #expect(l.aiFixed)
    }

    /// AI 晚到时系统翻译才回来：不要把 AI 的译文盖掉
    @Test func systemTranslationDoesNotOverwriteAI() {
        let m = CaptionsModel()
        let id = m.apply("Hello there.", isFinal: true)[0]
        m.applyCorrection(id, fixed: "Hello there.", translation: "你好。")
        m.setTranslation(id, "你好呀。")
        #expect(m.line(id)?.translated == "你好。")
    }
}
