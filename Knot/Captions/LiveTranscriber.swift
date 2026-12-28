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
    /// 送进识别器的音频总长、最后一次有声音的时刻（秒，识别器的时间轴）；音频线程写、主线程读
    private let lock = NSLock()
    private var fedSeconds = 0.0
    private var lastLoudSeconds = 0.0

    /// 语言模型没下载时先下载（英文一般系统已经有了）
    static func prepare(locale: Locale) async throws -> (SpeechTranscriber, AVAudioFormat) {
        guard let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw Failure.unsupportedLocale }
        let t = SpeechTranscriber(locale: match, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        try await installModel(for: t)
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Failure.noFormat }
        return (t, f)
    }

    /// 这种语言的识别模型没装就下载（第一次用时）
    static func installModel(for t: SpeechTranscriber) async throws {
        guard await AssetInventory.status(forModules: [t]) != .installed,
              let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) else { return }
        knotLog("captions: downloading speech model")
        try await request.downloadAndInstall()
    }

    init(transcriber: SpeechTranscriber, format: AVAudioFormat) {
        self.transcriber = transcriber
        self.format = format
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (inputStream, input) = AsyncStream<AnalyzerInput>.makeStream()
    }

    /// 识别出错停了（start 之前设好）
    var onError: @Sendable () -> Void = {}

    /// onResult(文字, 是不是整句) 在后台线程回调
    func start(onResult: @escaping @Sendable (String, Bool) -> Void) async throws {
        resultsTask = Task { [transcriber, onError] in
            do {
                for try await r in transcriber.results {
                    onResult(String(r.text.characters), r.isFinal)
                }
            } catch {
                knotLog("captions: results ended: \(error.localizedDescription)", level: "warn")
                onError()
            }
        }
        try? await analyzer.prepareToAnalyze(in: format)   // 先把模型载好，第一个字出得快
        try await analyzer.start(inputSequence: inputStream)
    }

    /// 已经送进去多少秒、最近连续安静了多久
    var clock: (fed: Double, quiet: Double) {
        lock.lock(); defer { lock.unlock() }
        return (fedSeconds, fedSeconds - lastLoudSeconds)
    }

    /// 让识别器把到现在为止的话定下来（在停顿处断句）
    func cut() async {
        let fed = clock.fed
        try? await analyzer.finalize(through: CMTime(seconds: fed, preferredTimescale: 1000))
    }

    private func note(_ buffer: AVAudioPCMBuffer) {
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        let loud = AudioLevel.rms(buffer) >= AudioLevel.quietThreshold
        lock.lock()
        fedSeconds += seconds
        if loud { lastLoudSeconds = fedSeconds }
        lock.unlock()
    }

    /// 任意格式的音频进来，转成识别要的格式再喂
    func append(_ buffer: AVAudioPCMBuffer) {
        note(buffer)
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

/// 一段音频的响度（均方根），用来判断是不是在停顿
enum AudioLevel {
    static let quietThreshold: Float = 0.008

    static func rms(_ b: AVAudioPCMBuffer) -> Float {
        let n = Int(b.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        if let f = b.floatChannelData?[0] {
            for i in 0..<n { sum += f[i] * f[i] }
        } else if let s = b.int16ChannelData?[0] {
            for i in 0..<n { let v = Float(s[i]) / 32768; sum += v * v }
        } else {
            return 1   // 不认识的格式：当作有声音，不触发断句
        }
        return (sum / Float(n)).squareRoot()
    }
}
