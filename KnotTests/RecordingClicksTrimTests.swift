import Testing
import AVFoundation
import ScreenCaptureKit
@testable import Knot

struct RecordingClicksTests {
    @available(macOS 15, *)
    @Test func clicksFollowSetting() {
        let c = SCStreamConfiguration()
        ScreenRecorder.applyOptions(c, systemAudio: false, microphone: false, showClicks: true)
        #expect(c.showMouseClicks)
        #expect(c.showsCursor)
        ScreenRecorder.applyOptions(c, systemAudio: false, microphone: false, showClicks: false)
        #expect(!c.showMouseClicks)
    }

    @MainActor @Test func showClicksDefaultsOn() {
        let d = UserDefaults(suiteName: "knot-clicks-\(UUID().uuidString)")!
        #expect(AppSettings(defaults: d).recordShowClicks)
    }
}

struct VideoTrimRangeTests {
    let dur = CMTime(seconds: 10, preferredTimescale: 600)

    /// 剪辑条两头没动（时间无效）= 不用剪
    @Test func untouchedMeansNoTrim() {
        #expect(VideoTrimmer.range(start: .invalid, end: .invalid, duration: dur) == nil)
        #expect(VideoTrimmer.range(start: .zero, end: dur, duration: dur) == nil)
    }

    @Test func trimmedRange() {
        let r = VideoTrimmer.range(start: CMTime(seconds: 2, preferredTimescale: 600), end: CMTime(seconds: 7, preferredTimescale: 600), duration: dur)
        #expect(r?.start.seconds == 2)
        #expect(r?.duration.seconds == 5)
        let tailOnly = VideoTrimmer.range(start: .invalid, end: CMTime(seconds: 4, preferredTimescale: 600), duration: dur)
        #expect(tailOnly?.start.seconds == 0)
        #expect(tailOnly?.duration.seconds == 4)
    }
}

struct VideoTrimmerTests {
    /// 现做一段 3 秒的小视频，剪成 1~2 秒那段：原文件被替换，时长约 1 秒
    @Test func trimsFileInPlace() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-trim-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("v.mp4")
        try await Self.makeVideo(url, seconds: 3)
        #expect(try await AVURLAsset(url: url).load(.duration).seconds > 2.8)

        try await VideoTrimmer.trim(url, range: CMTimeRange(start: CMTime(seconds: 1, preferredTimescale: 600),
                                                           duration: CMTime(seconds: 1, preferredTimescale: 600)))
        let d = try await AVURLAsset(url: url).load(.duration).seconds
        #expect(abs(d - 1) < 0.2, "duration \(d)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["v.mp4"])   // 没留临时文件
    }

    static func makeVideo(_ url: URL, seconds: Int) async throws {
        let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64])
        w.add(input)
        w.startWriting()
        w.startSession(atSourceTime: .zero)
        for i in 0..<(seconds * 10) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            memset(CVPixelBufferGetBaseAddress(pb!), Int32(i * 8 % 255), CVPixelBufferGetDataSize(pb!))
            CVPixelBufferUnlockBaseAddress(pb!, [])
            adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
        }
        input.markAsFinished()
        w.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds * 10), timescale: 10))
        await w.finishWriting()
    }
}
