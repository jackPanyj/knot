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
    }

    /// 上次选的方向记住，默认英译中
    @Test @MainActor func rememberedInSettings() {
        let suite = "knot-captions-\(UUID().uuidString)"
        let a = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        #expect(a.captionDirection == .auto)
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

struct AutoDirectionTests {
    /// 自动：用中文模型听（中英文都能转成字），每句看是哪种语言再决定往哪翻
    @Test func autoUsesChineseModelAndRoutesPerSentence() {
        let d = CaptionDirection.auto
        #expect(d.speechLocale.identifier == "zh_CN")
        let zh = d.languages(for: "我们先来看一下下周的发布计划。")
        #expect(zh.source.languageCode == .chinese && zh.target.languageCode == .english)
        let en = d.languages(for: "Let's revew the relase plan for nextweek.")
        #expect(en.source.languageCode == .english && en.target.languageCode == .chinese)
        #expect(en.target.script == .hanSimplified)
    }

    /// 中文里夹几个英文词，还是按中文算
    @Test func mixedSentenceCountsAsChinese() {
        let r = CaptionDirection.auto.languages(for: "这个 PR 我们 deadline 是周五")
        #expect(r.source.languageCode == .chinese)
    }

    /// 固定方向不看内容
    @Test func fixedDirectionsIgnoreContent() {
        #expect(CaptionDirection.enToZh.languages(for: "你好").source.languageCode == .english)
    }

    /// 英文行不按中文的 30 字切
    @Test func lineLengthFollowsContent() {
        #expect(CaptionDirection.auto.maxLineLength(for: "Let's review the release plan for next week and the budget") > 30)
        #expect(CaptionDirection.auto.maxLineLength(for: "我们先来看一下") == 30)
    }

    /// 标签上点一下：自动 → 英译中 → 中译英 → 自动
    @Test func cyclesThroughThree() {
        #expect(CaptionDirection.auto.next == .enToZh)
        #expect(CaptionDirection.enToZh.next == .zhToEn)
        #expect(CaptionDirection.zhToEn.next == .auto)
        #expect(CaptionDirection.auto.toggled == .auto)   // 「我」那一路也是自动
    }
}

struct MixedSegmentSplitTests {
    /// 同一段里英文句子和中文句子：各按自己的长度切，英文那句不被 30 字切断
    @Test func eachSentenceUsesItsOwnLength() {
        let s = "Let's review the release plan for next week, okay? 大家早上好，我们来看一下下周的发布计划截止日期是星期五。"
        let parts = CaptionSplitter.split(s) { CaptionDirection.auto.maxLineLength(for: $0) }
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
