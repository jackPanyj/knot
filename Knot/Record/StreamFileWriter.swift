import AVFoundation
import ScreenCaptureKit

/// 把 SCStream 的画面 / 声音写成 mp4。
/// 屏幕不动时系统不送新画面，停止时把最后一帧补到「按停止那一刻」，结尾静止的部分才不会被截掉
final class StreamFileWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.jack.knot.record")
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let systemAudio: AVAssetWriterInput?
    private let mic: AVAssetWriterInput?
    // 以下只在 queue 上读写
    private var started = false
    private var lastBuffer: CVPixelBuffer?
    private var lastTime: CMTime = .invalid
    private var clock = PauseClock()
    private var pausedBuffer: CVPixelBuffer?
    private var failed = false

    init(url: URL, width: Int, height: Int, systemAudio wantsAudio: Bool, microphone wantsMic: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // 每 3 秒落一次盘：Knot 崩了、被强制退出时，已经录下的部分也能打开。正常收尾后还是普通 mp4
        writer.movieFragmentInterval = CMTime(value: 3, timescale: 1)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: Self.codec(width: width, height: height),
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: Self.colorProperties,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(2_000_000, width * height * 6),
                AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalKey: 60,
                // 屏幕常常好几秒才变一次：允许重排的话，帧间隔一大，分段落盘就会失败（-16341）
                AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        writer.add(video)
        func audioInput() -> AVAssetWriterInput {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000,
            ])
            i.expectsMediaDataInRealTime = true
            return i
        }
        systemAudio = wantsAudio ? audioInput() : nil
        mic = wantsMic ? audioInput() : nil
        super.init()
        [systemAudio, mic].compactMap { $0 }.forEach { writer.add($0) }
    }

    /// 写不下去了（比如硬盘满）：只报一次，在 queue 上回调
    var onFailure: (@Sendable (Error?) -> Void)?

    /// 画面是 sRGB。不写标记的话播放器只能猜，颜色会发淡（蓝 51,153,230 变成 82,169,230）
    static var colorProperties: [String: String] {
        // macOS 14 没有 sRGB 曲线这个选项：标成 709，系统会按 709 换算好再存
        var curve = AVVideoTransferFunction_ITU_R_709_2
        if #available(macOS 15, *) { curve = AVVideoTransferFunction_IEC_sRGB }
        return [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: curve,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
    }

    /// 硬件 H.264 最大 4096×2304，再大（5K、6K 屏）用 HEVC
    static func codec(width: Int, height: Int) -> AVVideoCodecType { width <= 4096 && height <= 2304 ? .h264 : .hevc }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) { handle(sb, of: type) }

    func handle(_ sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        switch type {
        case .screen:
            // 只要完整的新画面（静止时系统会送 idle 帧，没有图像）
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
                  let pb = sb.imageBuffer else { return }
            guard let t = clock.map(sb.presentationTimeStamp) else {
                // 暂停中的画面不写，只记住最新的一张：继续后屏幕没再动的话，系统不会再送新画面
                if clock.isPaused { pausedBuffer = pb }
                return
            }
            write(pb, at: t)
        case .audio:
            if started, let systemAudio, systemAudio.isReadyForMoreMediaData, let out = retimed(sb), !systemAudio.append(out) { checkFailure() }
        case .microphone:
            if started, let mic, mic.isReadyForMoreMediaData, let out = retimed(sb), !mic.append(out) { checkFailure() }
        @unknown default:
            break
        }
    }

    /// 暂停 / 继续（主机时钟时间，和画面时间戳同一个时钟）
    func pause(at t: CMTime) { queue.async { [self] in clock.pause(at: t) } }
    func resume(at t: CMTime) {
        queue.async { [self] in
            clock.resume(at: t)
            if let pb = pausedBuffer, let mapped = clock.map(t) { write(pb, at: mapped) }
            pausedBuffer = nil
        }
    }

    private func write(_ pb: CVPixelBuffer, at t: CMTime) {
        if !started {
            guard writer.startWriting() else { checkFailure(); return }
            writer.startSession(atSourceTime: t)
            started = true
        }
        guard video.isReadyForMoreMediaData else { checkFailure(); return }
        if adaptor.append(pb, withPresentationTime: t) {
            lastBuffer = pb
            lastTime = t
        } else {
            checkFailure()
        }
    }

    private func checkFailure() {
        guard writer.status == .failed, !failed else { return }
        failed = true
        knotLog("recording write failed: \(writer.error.map { "\($0)" } ?? "unknown")", level: "error")
        onFailure?(writer.error)
    }

    /// 声音按暂停扣掉的时长往前挪；暂停中的丢掉
    private func retimed(_ sb: CMSampleBuffer) -> CMSampleBuffer? {
        guard let t = clock.map(sb.presentationTimeStamp) else { return nil }
        let shift = sb.presentationTimeStamp - t
        if shift == .zero { return sb }
        var timing = (try? sb.sampleTimingInfos()) ?? []
        for i in timing.indices {
            timing[i].presentationTimeStamp = timing[i].presentationTimeStamp - shift
            if timing[i].decodeTimeStamp.isValid { timing[i].decodeTimeStamp = timing[i].decodeTimeStamp - shift }
        }
        return try? CMSampleBuffer(copying: sb, withNewTiming: timing)
    }

    /// 停止：最后一帧补到 end（主机时钟时间），再收尾写文件。返回是否写成功
    func finish(at end: CMTime) async -> Bool {
        await withCheckedContinuation { c in
            queue.async { [self] in
                guard started, writer.status == .writing else { c.resume(returning: false); return }
                let end = clock.mapEnd(end)   // 暂停着停的，补到暂停那一刻
                if let lastBuffer, lastTime.isValid, CMTimeGetSeconds(end - lastTime) > 0.05, video.isReadyForMoreMediaData {
                    adaptor.append(lastBuffer, withPresentationTime: end)
                }
                [video, systemAudio, mic].compactMap { $0 }.forEach { $0.markAsFinished() }
                // 明确在 end 收尾：不然编码器会把最后一帧的时长按前一个间隔算（暂停过的话会多出一截）
                if end > lastTime { writer.endSession(atSourceTime: end) }
                writer.finishWriting { [writer] in c.resume(returning: writer.status == .completed) }
            }
        }
    }
}
