import Testing
import AVFoundation
import ScreenCaptureKit
@testable import Knot

/// 直接喂画面，不真的录屏
struct StreamFileWriterTests {
    private func frame(_ seconds: Double, gray: UInt8 = 128, size: Int = 64) -> CMSampleBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, size, size == 5120 ? 2880 : size, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        memset(CVPixelBufferGetBaseAddress(pb!), Int32(gray), CVPixelBufferGetDataSize(pb!))
        CVPixelBufferUnlockBaseAddress(pb!, [])
        var fmt: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb!, formatDescriptionOut: &fmt)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: at(seconds), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb!, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
        let list = CMSampleBufferGetSampleAttachmentsArray(sb!, createIfNecessary: true)! as NSArray
        (list[0] as! NSMutableDictionary)[SCStreamFrameInfo.status.rawValue] = SCFrameStatus.complete.rawValue
        return sb!
    }

    private func at(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    private func tempURL() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("knot-rec-\(UUID().uuidString).mp4") }

    private func feed(_ w: StreamFileWriter, _ sb: CMSampleBuffer) async throws {
        w.queue.sync { w.handle(sb, of: .screen) }
        try await Task.sleep(for: .milliseconds(8))
    }

    /// 录到一半 Knot 崩了 / 被强制退出：文件没收尾，已经录下的部分也要能打开
    @Test func playableWithoutFinishing() async throws {
        let url = tempURL()
        let w = try StreamFileWriter(url: url, width: 64, height: 64, systemAudio: false, microphone: false)
        for i in 0..<300 { try await feed(w, frame(100 + Double(i) / 30, gray: UInt8(i % 250))) }
        try await Task.sleep(for: .milliseconds(500))
        let copy = tempURL()
        try FileManager.default.copyItem(at: url, to: copy)
        let duration = (try? await AVURLAsset(url: copy).load(.duration).seconds) ?? 0
        #expect(duration > 4, "\(duration)")
        _ = await w.finish(at: at(110))
    }

    private func audio(_ seconds: Double, frames: Int = 4800) -> CMSampleBuffer {
        let f = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let pcm = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(frames))!
        pcm.frameLength = AVAudioFrameCount(frames)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: at(seconds), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: f.formatDescription,
                             sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
                             sampleBufferOut: &sb)
        CMSampleBufferSetDataBufferFromAudioBufferList(sb!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList)
        return sb!
    }

    /// 屏幕好几秒才变一次、声音一直有：分段落盘不能把录像弄坏
    @Test(arguments: [64, 5120]) func sparseFramesWithAudioFinish(size: Int) async throws {
        let url = tempURL()
        let height = size == 64 ? 64 : 2880
        let w = try StreamFileWriter(url: url, width: size, height: height, systemAudio: true, microphone: false)
        for tenth in 0..<200 {
            let t = 100 + Double(tenth) / 10
            if [0, 1, 80, 90, 170].contains(tenth) { try await feed(w, frame(t, gray: UInt8(tenth), size: size)) }
            w.queue.sync { w.handle(audio(t), of: .audio) }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(await w.finish(at: at(120)))
        #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 20) < 0.2)
    }

    /// 写不下去要说一声，不能一直假装在录
    @Test func reportsWriteFailureOnce() async throws {
        let w = try StreamFileWriter(url: tempURL(), width: 64, height: 64, systemAudio: false, microphone: false)
        let count = Counter()
        w.onFailure = { _ in count.add() }
        try await feed(w, frame(100))
        for _ in 0..<5 { try await feed(w, frame(90)) }   // 时间倒退：写入会失败
        #expect(count.value == 1)
    }

    /// 暂停时画面变了、继续后没再动：继续之后应该是新画面
    @Test func frameChangedWhilePausedShowsAfterResume() async throws {
        let url = tempURL()
        let w = try StreamFileWriter(url: url, width: 64, height: 64, systemAudio: false, microphone: false)
        try await feed(w, frame(100, gray: 10))
        w.pause(at: at(101))
        try await feed(w, frame(102, gray: 240))
        w.resume(at: at(103))
        #expect(await w.finish(at: at(105)))
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        let img = try await g.image(at: at(2)).image
        #expect(brightness(img) > 180, "\(brightness(img))")
    }

    private func brightness(_ img: CGImage) -> Int {
        var px = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(px[0])
    }

    /// 硬件 H.264 最大 4096×2304：再大（5K、6K 屏）改用 HEVC
    @Test func picksCodecBySize() {
        #expect(StreamFileWriter.codec(width: 3840, height: 2160) == .h264)
        #expect(StreamFileWriter.codec(width: 5120, height: 2880) == .hevc)
        #expect(StreamFileWriter.codec(width: 2160, height: 3840) == .hevc)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func add() { lock.withLock { n += 1 } }
        var value: Int { lock.withLock { n } }
    }
}
