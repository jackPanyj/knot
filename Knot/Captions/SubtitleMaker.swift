import AVFoundation
import Speech
import Translation

/// 视频转字幕：读出声音 → 系统离线识别（每个字带时间）→ 断句 →（有 Apple 智能的话 AI 改错字）→ 翻译 → 原文件旁边写一个 .srt
@available(macOS 26, *)
enum SubtitleMaker {
    /// 识别模型和（要译文的话）翻译语言包都装好了没有
    static func isReady(_ options: Subtitles.Options) async -> Bool {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: options.direction.speechLocale),
              await AssetInventory.status(forModules: [transcriber(locale)]) == .installed else { return false }
        if options.content == .original { return true }
        return await packStatus(options.direction) == .installed
    }

    static func make(_ url: URL, options: Subtitles.Options,
                     progress: @escaping @Sendable (Subtitles.Step) -> Void) async throws -> (url: URL, count: Int) {
        let d = options.direction
        progress(.preparing)
        // 缺语言包先说，别等识别完了才失败
        if options.content != .original, await packStatus(d) == .supported {
            throw TranslationError.languagePackNotInstalled("\(d.source.minimalIdentifier) → \(d.target.minimalIdentifier)")
        }
        let tokens = try await recognize(url, locale: d.speechLocale) { progress(.recognizing($0)) }
        var cues = Subtitles.cues(from: tokens, chinese: d == .zhToEn)
        guard !cues.isEmpty else { throw Subtitles.Failure.noSpeech }
        let ai = options.ai && SubtitleAI.isAvailable, title = SubtitleAI.title(of: url)
        if ai {
            let fixed = await SubtitleAI.correct(cues.map(\.text), title: title, chinese: d == .zhToEn, ask: SubtitleAI.askModel) { progress(.correcting($0)) }
            for i in cues.indices { cues[i].text = fixed[i] }
        }
        if options.content != .original {
            if ai {
                let translated = await SubtitleAI.translate(cues.map(\.text), title: title, toChinese: d == .enToZh, ask: SubtitleAI.askModel) { progress(.translating($0)) }
                for i in cues.indices { cues[i].translated = translated[i] }
            }
            // 没用 AI，或者 AI 漏了的那几句：系统翻译
            let missing = cues.indices.filter { cues[$0].translated == nil }
            if !missing.isEmpty {
                let translated = try await AppleTranslationEngine.translateAll(missing.map { cues[$0].text }, from: d.source, to: d.target) { if !ai { progress(.translating($0)) } }
                for (i, t) in zip(missing, translated) { cues[i].translated = t }
                if ai { knotLog("subtitle ai: \(missing.count)/\(cues.count) lines fell back to system translation") }
            }
        }
        let out = MediaConverter.outputURL(for: url, ext: "srt")
        do { try Subtitles.srt(cues, content: options.content).write(to: out, atomically: true, encoding: .utf8) } catch {
            throw MediaConverter.ConvertError.cannotWrite
        }
        return (out, cues.count)
    }

    private static func packStatus(_ d: CaptionDirection) async -> LanguageAvailability.Status {
        await LanguageAvailability().status(from: d.source, to: d.target)
    }

    private static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }

    private static func recognize(_ url: URL, locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws -> [Subtitles.Token] {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack], duration: Double
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
            duration = try await asset.load(.duration).seconds
        } catch { throw MediaConverter.ConvertError.unreadable }
        guard !tracks.isEmpty else { throw Subtitles.Failure.noAudio }

        guard let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw LiveTranscriber.Failure.unsupportedLocale }
        let transcriber = transcriber(match)
        try await LiveTranscriber.installModel(for: transcriber)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw LiveTranscriber.Failure.noFormat }
        let audio = try AudioFeed(asset: asset, tracks: tracks, format: format)

        let results = Task {
            var tokens: [Subtitles.Token] = []
            for try await r in transcriber.results {
                for run in r.text.runs {
                    let text = String(r.text[run.range].characters)
                    if let t = run.audioTimeRange { tokens.append(.init(text: text, start: t.start.seconds, end: t.end.seconds)) }
                    else if !tokens.isEmpty { tokens[tokens.count - 1].text += text }
                }
                if duration > 0 { progress(min(1, r.range.end.seconds / duration)) }
            }
            return tokens
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        do {
            if let last = try await analyzer.analyzeSequence(audio) { try await analyzer.finalizeAndFinish(through: last) }
            else { await analyzer.cancelAndFinishNow() }
            try audio.check()
        } catch {
            results.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await results.value
    }
}

/// 识别器要一块、就从视频里读一块（直接解成它要的格式），几小时的视频也不会整个读进内存
@available(macOS 26, *)
private final class AudioFeed: AsyncSequence, AsyncIteratorProtocol, @unchecked Sendable {
    typealias Element = AnalyzerInput
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput
    private let format: AVAudioFormat
    /// 接下来应该是哪个时刻；对得上就不标时间，免得差零点几毫秒被当成时间倒退
    private var expected: CMTime?

    init(asset: AVAsset, tracks: [AVAssetTrack], format: AVAudioFormat) throws {
        do { reader = try AVAssetReader(asset: asset) } catch { throw MediaConverter.ConvertError.unreadable }
        self.format = format
        // 录屏的系统声音和麦克风是两条轨道，混在一起听
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw MediaConverter.ConvertError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw MediaConverter.ConvertError.unreadable }
    }

    func makeAsyncIterator() -> AudioFeed { self }

    func next() async -> AnalyzerInput? { autoreleasepool { read() } }

    private func read() -> AnalyzerInput? {
        while let sample = output.copyNextSampleBuffer() {
            let n = CMSampleBufferGetNumSamples(sample)
            guard n > 0 else { continue }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
            buffer.frameLength = AVAudioFrameCount(n)
            guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(n), into: buffer.mutableAudioBufferList) == noErr else { continue }
            let start = CMSampleBufferGetPresentationTimeStamp(sample)
            let jumped = expected.map { (start - $0).seconds > 0.01 } ?? true
            let from = jumped ? start : expected ?? start
            expected = from + CMTime(value: CMTimeValue(n), timescale: CMTimeScale(format.sampleRate))
            return AnalyzerInput(buffer: buffer, bufferStartTime: jumped ? start : nil)
        }
        return nil
    }

    /// 读到一半出错（文件坏了）要报出来，不能当成读完了
    func check() throws {
        if reader.status == .failed { throw MediaConverter.ConvertError.exportFailed(reader.error?.localizedDescription ?? "") }
    }
}
