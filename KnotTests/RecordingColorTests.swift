import AVFoundation
import CoreGraphics
import ScreenCaptureKit
import Testing
@testable import Knot

/// 录屏的颜色：以前按屏幕自己的广色域存、又不写色彩标记，播放器只能猜，颜色发淡
struct RecordingColorTests {
    private static let blue: [Int] = [51, 153, 230]

    /// 系统按 sRGB 送画面，和写进文件的标记对得上
    @Test func capturesInSRGB() {
        let c = SCStreamConfiguration()
        ScreenRecorder.applyOptions(c, systemAudio: false, microphone: false, showClicks: false)
        // 没设时是空的，Swift 里却标成非空，直接比较会崩
        #expect(c.perform(NSSelectorFromString("colorSpaceName"))?.takeUnretainedValue() as? String == CGColorSpace.sRGB as String)
    }

    /// 录下来、剪过、压缩过，读出来都还是原来的颜色
    @Test func keepsColorThroughSaveTrimAndCompress() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-color-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("v.mp4")
        try await Self.record(to: url)
        let saved = try await Self.color(of: url)
        #expect(Self.close(saved, Self.blue), "录屏 \(saved)")
        // macOS 14 没有 sRGB 曲线这个标记，用 709 的
        var curve = kCVImageBufferTransferFunction_ITU_R_709_2 as String
        if #available(macOS 15, *) { curve = kCVImageBufferTransferFunction_sRGB as String }
        #expect(try await Self.tags(of: url) == [AVVideoColorPrimaries_ITU_R_709_2, curve, AVVideoYCbCrMatrix_ITU_R_709_2])

        let small = try await MediaConverter.compressVideo(url, box: nil, requireSmaller: false)
        let compressed = try await Self.color(of: small)
        #expect(Self.close(compressed, Self.blue), "压缩后 \(compressed)")

        try await VideoTrimmer.trim(url, range: CMTimeRange(start: CMTime(value: 1, timescale: 2), duration: CMTime(value: 1, timescale: 1)))
        let trimmed = try await Self.color(of: url)
        #expect(Self.close(trimmed, Self.blue), "剪过 \(trimmed)")
    }

    /// 编码有 1～2 级误差，正常
    private static func close(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 3 } }

    /// 照 ScreenCaptureKit 送来的样子（BGRA，带色彩空间，状态是完整画面）喂 2 秒纯色画面
    private static func record(to url: URL) async throws {
        let w = 320, h = 240
        let writer = try StreamFileWriter(url: url, width: w, height: h, systemAudio: false, microphone: false)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let pb = try #require(made)
        CVPixelBufferLockBaseAddress(pb, [])
        let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(pb)
        for y in 0..<h {
            for x in 0..<w {
                for (i, v) in [blue[2], blue[1], blue[0], 255].enumerated() { base[y * row + x * 4 + i] = UInt8(v) }
            }
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        CVBufferSetAttachment(pb, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
        let format = try CMVideoFormatDescription(imageBuffer: pb)
        for i in 0..<20 {
            let t = CMTime(value: CMTimeValue(i), timescale: 10)
            let sb = try CMSampleBuffer(imageBuffer: pb, formatDescription: format,
                                        sampleTiming: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: t, decodeTimeStamp: .invalid))
            let list = try #require(CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) as? [NSMutableDictionary])
            list[0][SCStreamFrameInfo.status.rawValue] = SCFrameStatus.complete.rawValue
            writer.queue.sync { writer.handle(sb, of: .screen) }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await writer.finish(at: CMTime(value: 2, timescale: 1)))
    }

    /// 播放器看到的颜色（按文件里的标记换算成 sRGB）
    private static func color(of url: URL) async throws -> [Int] {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        let image = try await g.image(at: CMTime(value: 1, timescale: 2)).image
        var px = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
        return px.prefix(3).map(Int.init)
    }

    private static func tags(of url: URL) async throws -> [String?] {
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        let format = try #require(try await track.load(.formatDescriptions).first)
        return [kCMFormatDescriptionExtension_ColorPrimaries, kCMFormatDescriptionExtension_TransferFunction, kCMFormatDescriptionExtension_YCbCrMatrix]
            .map { CMFormatDescriptionGetExtension(format, extensionKey: $0) as? String }
    }
}
