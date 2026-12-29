import Testing
import AppKit
import AVFoundation
import Speech
import SwiftUI
@testable import Knot

/// 视频转字幕：带时间的识别结果 → 一句一句 → SRT
struct SubtitlesTests {
    typealias Token = Subtitles.Token

    /// 每个字一个 token，默认 0.18 秒；「|」表示这里停顿了 0.5 秒。
    /// 识别器会把停顿算进后一个字的时长里（实测「赚钱|不用」的「不」有 0.66 秒），这里照样造
    private func zh(_ s: String, from start: Double = 0) -> [Token] {
        var t = start, pause = 0.0, out: [Token] = []
        for ch in s {
            if ch == "|" { pause += 0.5; continue }
            out.append(Token(text: String(ch), start: t, end: t + 0.18 + pause))
            t += 0.18 + pause
            pause = 0
        }
        return out
    }

    private func en(_ s: String) -> [Token] {
        var t = 0.0
        return s.split(separator: " ").enumerated().map { i, w in
            defer { t += 0.3 }
            return Token(text: (i == 0 ? "" : " ") + w, start: t, end: t + 0.3)
        }
    }

    @Test func breaksAtSentenceEnds() {
        let c = Subtitles.cues(from: zh("第一句话。第二句话？第三句"), chinese: true)
        #expect(c.map(\.text) == ["第一句话", "第二句话？", "第三句"], "句尾的句号去掉，问号留着")
    }

    /// 中文识别几乎不带标点，要靠停顿断句
    @Test func breaksAtPauses() {
        let c = Subtitles.cues(from: zh("我出来做牛马就是为了赚钱|不用给我压力"), chinese: true)
        #expect(c.map(\.text) == ["我出来做牛马就是为了赚钱", "不用给我压力"])
        // 停顿算在「不」里：第二句等真的开口才出现，不能提前半秒
        let pauseStart = 12 * 0.18
        #expect(c[1].start > pauseStart + 0.3)
    }

    /// 太长：先在逗号处切，没有逗号就在词和词之间切，不把一个词切成两半
    @Test func splitsLongLines() {
        let comma = Subtitles.cues(from: zh("今天给大家介绍三个小工具，每天能帮我省下一个小时"), chinese: true)
        #expect(comma.map(\.text) == ["今天给大家介绍三个小工具", "每天能帮我省下一个小时"])

        let none = Subtitles.cues(from: zh("我们公司最近正在开发一个可以自动生成字幕的桌面软件"), chinese: true)
        #expect(none.count == 2)
        #expect(none.map(\.text).joined() == "我们公司最近正在开发一个可以自动生成字幕的桌面软件")
        for word in ["公司", "最近", "正在", "开发", "一个", "可以", "自动", "生成", "字幕", "桌面", "软件"] {
            #expect(none.contains { $0.text.contains(word) }, "「\(word)」被切开了：\(none.map(\.text))")
        }
        #expect(none.allSatisfy { $0.text.count <= 18 })
    }

    @Test func englishKeepsWordsAndPunctuation() {
        let c = Subtitles.cues(from: en("Hello everyone. It remembers everything you copy, so you never lose a link again, and it is completely free."), chinese: false)
        #expect(c.first?.text == "Hello everyone.")
        #expect(c.count == 3)
        #expect(c.allSatisfy { $0.text.count <= 64 && !$0.text.hasPrefix(" ") })
        #expect(c[1].text.hasSuffix(","), "在逗号处切：\(c.map(\.text))")
    }

    /// 识别结果里标点前面带空格，中文字之间不能有空格；中英混排的空格留着
    @Test func tidiesSpaces() {
        var t = zh("只要钱到位")
        t.append(Token(text: " ，", start: 0.9, end: 1.0))
        t += zh("我自己劝我自己", from: 1.0)
        #expect(Subtitles.cues(from: t, chinese: true).map(\.text) == ["只要钱到位，我自己劝我自己"])
        let mixed = [Token(text: "用", start: 0, end: 0.2), Token(text: " Claude", start: 0.2, end: 0.6), Token(text: " Code", start: 0.6, end: 0.9), Token(text: "写", start: 0.9, end: 1.1)]
        #expect(Subtitles.cues(from: mixed, chinese: true).map(\.text) == ["用 Claude Code 写"], "英文两边都空一格")
        let number = [Token(text: "怎么", start: 0, end: 0.4), Token(text: " 30", start: 0.4, end: 0.8), Token(text: "天", start: 0.8, end: 1)]
        #expect(Subtitles.cues(from: number, chinese: true).map(\.text) == ["怎么30天"], "数字两边不空")
    }

    /// 停顿处只剩一个字（「那……有没有」）：并到挨着的那句，不单独闪一行；离得远就不并
    @Test func joinsSingleCharacterLines() {
        #expect(Subtitles.cues(from: zh("我这不正上着班呢吗？那|有没有不上班的"), chinese: true).map(\.text) == ["我这不正上着班呢吗？", "那有没有不上班的"])
        #expect(Subtitles.cues(from: zh("我这不正上着班呢吗||那|有没有不上班的"), chinese: true).map(\.text) == ["我这不正上着班呢吗", "那有没有不上班的"], "并到停顿短的那边")
        #expect(Subtitles.cues(from: zh("今天天气真好|啊"), chinese: true).map(\.text) == ["今天天气真好啊"])
        #expect(Subtitles.cues(from: zh("好。") + zh("过了很久才说第二句", from: 5), chinese: true).count == 2)
    }

    /// 字幕不重叠、按时间排好；很短的一句至少停 0.8 秒（后面有空的话）
    @Test func timesNeverOverlap() {
        let c = Subtitles.cues(from: zh("好。") + zh("第二句话来了。第三句话|第四句话", from: 3), chinese: true)
        #expect(c.count == 4)
        for (a, b) in zip(c, c.dropFirst()) { #expect(a.end <= b.start) }
        #expect(c[0].end - c[0].start >= 0.8)
        #expect(c.allSatisfy { $0.end > $0.start })
    }

    @Test func emptyAndPunctuationOnly() {
        #expect(Subtitles.cues(from: [], chinese: true).isEmpty)
        #expect(Subtitles.cues(from: [Token(text: "。", start: 0, end: 1)], chinese: true).isEmpty)
    }

    @Test func srtFormat() {
        let cues = [Subtitles.Cue(start: 0.0604, end: 2.88, text: "大家好", translated: "Hello everyone"),
                    Subtitles.Cue(start: 3661.5, end: 3662.9996, text: "再见", translated: nil)]
        #expect(Subtitles.srt(cues, content: .both) == """
        1
        00:00:00,060 --> 00:00:02,880
        大家好
        Hello everyone

        2
        01:01:01,500 --> 01:01:03,000
        再见


        """)
        #expect(Subtitles.srt(cues, content: .original).contains("Hello") == false)
        #expect(Subtitles.srt(cues, content: .translated).contains("大家好") == false)
    }

    /// 默认按系统语言猜视频里说的是什么：中文系统默认说中文
    @Test func defaultDirection() {
        #expect(Subtitles.Options.standard(preferred: ["zh-Hans-CN", "en-US"]).direction == .zhToEn)
        #expect(Subtitles.Options.standard(preferred: ["en-US"]).direction == .enToZh)
        #expect(Subtitles.Options.standard(preferred: []).content == .both)
    }
}

/// 真的跑一遍：系统朗读一段英文 → 识别 → 翻译 → 写 .srt。没装识别模型或语言包的电脑上跳过
struct SubtitleMakerTests {
    static func ready() async -> Bool {
        guard #available(macOS 26, *) else { return false }
        return await SubtitleMaker.isReady(.init(direction: .enToZh, content: .both))
    }

    private func speech(_ text: String) throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-subs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let out = d.appendingPathComponent("talk.m4a")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-v", "Samantha", "--file-format=m4af", "--data-format=aac", "-o", out.path, text]
        try p.run()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        return out
    }

    @Test(.enabled("没装语音识别模型或翻译语言包") { await ready() })
    func makesBilingualSRT() async throws {
        guard #available(macOS 26, *) else { return }
        let src = try speech("Hello everyone, welcome back to the channel. Today I want to show you three small tools.")
        let r = try await SubtitleMaker.make(src, options: .init(direction: .enToZh, content: .both, ai: false)) { _ in }
        #expect(r.url.lastPathComponent == "talk.srt")
        let text = try String(contentsOf: r.url, encoding: .utf8)
        #expect(text.contains("welcome back to the channel"))
        #expect(text.hasPrefix("1\n00:00:0"))
        #expect(CaptionDirection.looksChinese(text.components(separatedBy: "\n").first { CaptionDirection.looksChinese($0) } ?? ""), "没有中文译文：\(text)")
        #expect(r.count >= 2)
    }

    @Test(.enabled("没装语音识别模型或翻译语言包") { await ready() })
    func silentVideoSaysSo() async throws {
        guard #available(macOS 26, *) else { return }
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-subs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let v = d.appendingPathComponent("mute.mov")
        try await MediaConverterTests.makeVideo(v, w: 64, h: 64, frames: 10)
        await #expect(throws: Subtitles.Failure.noAudio) {
            _ = try await SubtitleMaker.make(v, options: .init(direction: .enToZh, content: .original)) { _ in }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: d.path) == ["mute.mov"], "失败了不留空文件")
    }
}

/// 转换窗口里的「字幕文件」
@MainActor
struct SubtitleConvertModelTests {
    /// 字幕不是压缩：不显示「-100%」，也不算进「共省下」
    @Test func subtitlesDontCountAsSaving() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-subs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let v = d.appendingPathComponent("a.mov")
        try await MediaConverterTests.makeVideo(v, w: 320, h: 240, frames: 30)
        let m = ConvertModel()
        m.add([v])
        m.videoTarget = .subtitles
        m.makeSubtitles = { url, _, progress in
            progress(.recognizing(0.5))
            try await Task.sleep(for: .milliseconds(100))
            #expect(await m.items[0].progress == Subtitles.Step.recognizing(0.5).text)
            let out = url.deletingPathExtension().appendingPathExtension("srt")
            try Data("1".utf8).write(to: out)
            return (out, 12)
        }
        await m.run()
        #expect(m.items[0].state == .done)
        #expect(m.items[0].output?.lastPathComponent == "a.srt")
        #expect(m.items[0].note == String(localized: "共 \(12) 句字幕"))
        #expect(m.savedBytes == 0)
        #expect(ConvertRow.change(from: m.items[0].size, to: m.items[0].outputSize) == nil)
    }

    /// 缺翻译语言包：这个文件标成失败，窗口上给下载按钮
    @Test func missingLanguagePack() async throws {
        let m = ConvertModel()
        m.add([URL(fileURLWithPath: "/a/1.mov")])
        m.videoTarget = .subtitles
        m.makeSubtitles = { _, _, _ in throw TranslationError.languagePackNotInstalled("zh → en") }
        await m.run()
        if case .failed = m.items[0].state {} else { Issue.record("\(m.items[0].state)") }
        #expect(m.needsLanguagePack)
        m.makeSubtitles = { url, _, _ in (url, 1) }
        await m.run()
        #expect(!m.needsLanguagePack)
    }

    /// 有苹果智能才给「AI 改错和翻译」，默认开；没有的电脑照旧
    @Test func aiSwitch() async throws {
        let m = ConvertModel()
        m.add([URL(fileURLWithPath: "/a/1.mov")])
        m.videoTarget = .subtitles
        #expect(m.subtitles.ai)
        let got = Box()
        m.makeSubtitles = { url, o, _ in await got.set(o.ai); return (url, 1) }
        m.aiAvailable = false
        await m.run()
        #expect(await got.value == false)
        m.aiAvailable = true
        await m.run()
        #expect(await got.value == true)
        m.subtitles.ai = false
        await m.run()
        #expect(await got.value == false)
    }
    private actor Box { var value: Bool?; func set(_ v: Bool) { value = v } }

    /// 没装播放器的 Mac 不认识 .srt，双击打不开；Knot 声明它是纯文本，系统就会用文本编辑打开，按空格也能预览
    @Test func srtOpensAsText() throws {
        let types = try #require(Bundle.main.object(forInfoDictionaryKey: "UTImportedTypeDeclarations") as? [[String: Any]])
        let srt = try #require(types.first { (($0["UTTypeTagSpecification"] as? [String: Any])?["public.filename-extension"] as? [String]) == ["srt"] })
        #expect(srt["UTTypeConformsTo"] as? [String] == ["public.plain-text"])
    }

    @Test func onlyOfferedOnSupportedSystems() {
        let listed = MediaConverter.VideoTarget.available.contains(.subtitles)
        if #available(macOS 26, *) { #expect(listed) } else { #expect(!listed) }
    }
}
