import AVFoundation
import Speech

/// 系统离线语音识别（macOS 26 的 SpeechAnalyzer）：喂音频，吐出半句和整句
@available(macOS 26, *)
final class LiveTranscriber: @unchecked Sendable {
    enum Failure: LocalizedError {
        case unsupportedLocale, noFormat
        var errorDescription: String? {
            switch self {
            case .unsupportedLocale: String(localized: "系统语音识别不支持这种语言")
            case .noFormat: String(localized: "系统语音识别没准备好")
            }
        }
    }

    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let inputStream: AsyncStream<AnalyzerInput>
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?
    private var resultsTask: Task<Void, Never>?

    /// 语言模型没下载时先下载（英文一般系统已经有了）
    static func prepare(locale: Locale) async throws -> (SpeechTranscriber, AVAudioFormat) {
        guard let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw Failure.unsupportedLocale }
        let t = SpeechTranscriber(locale: match, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        if await AssetInventory.status(forModules: [t]) != .installed,
           let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
            knotLog("captions: downloading speech model for \(match.identifier)")
            try await request.downloadAndInstall()
        }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Failure.noFormat }
        return (t, f)
    }

    init(transcriber: SpeechTranscriber, format: AVAudioFormat) {
        self.transcriber = transcriber
        self.format = format
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (inputStream, input) = AsyncStream<AnalyzerInput>.makeStream()
    }

    /// onResult(文字, 是不是整句) 在后台线程回调
    func start(onResult: @escaping @Sendable (String, Bool) -> Void) async throws {
        resultsTask = Task { [transcriber] in
            do {
                for try await r in transcriber.results {
                    onResult(String(r.text.characters), r.isFinal)
                }
            } catch {
                knotLog("captions: results ended: \(error.localizedDescription)", level: "warn")
            }
        }
        try await analyzer.start(inputSequence: inputStream)
    }

    /// 任意格式的音频进来，转成识别要的格式再喂
    func append(_ buffer: AVAudioPCMBuffer) {
        if buffer.format == format { input.yield(AnalyzerInput(buffer: buffer)); return }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
    }

    func finish() async {
        input.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        _ = await resultsTask?.value
    }

    func cancel() async {
        input.finish()
        await analyzer.cancelAndFinishNow()
        resultsTask?.cancel()
    }
}
