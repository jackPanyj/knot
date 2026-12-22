import Testing
import AppKit
import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
@testable import Knot

/// 格式转换：图片、视频都用系统自带的 ImageIO / AVFoundation，不碰 ffmpeg
struct MediaConverterTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 画一张 w×h 的图：左半边红、右半边透明（测 JPG 白底用）
    private func makePNG(_ url: URL, w: Int, h: Int, transparentRight: Bool = false) throws {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: transparentRight ? w / 2 : w, height: h))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(dest))
    }

    private func imageInfo(_ url: URL) -> (type: String, w: Int, h: Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(src),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (type as String, w, h)
    }

    /// 生成一段 w×h、frames 帧（30fps）的 H.264 视频
    static func makeVideo(_ url: URL, w: Int, h: Int, frames: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            memset(CVPixelBufferGetBaseAddress(pb!), Int32(i * 8 % 255), CVPixelBufferGetDataSize(pb!))
            CVPixelBufferUnlockBaseAddress(pb!, [])
            adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }

    /// 给视频配两条声音：第一条静音（系统声音），第二条有声（麦克风），和录屏写出来的一样
    static func addTwoAudioTracks(to video: URL, output: URL) async throws {
        func wav(_ url: URL, amplitude: Float) throws {
            let f = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
            let file = try AVAudioFile(forWriting: url, settings: f.settings)
            let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 96_000)!
            b.frameLength = 96_000
            for i in 0..<96_000 { b.floatChannelData![0][i] = amplitude * sin(Float(i) * 2 * .pi * 440 / 48_000) }
            try file.write(from: b)
        }
        let dir = output.deletingLastPathComponent()
        let quiet = dir.appendingPathComponent("quiet.wav"), voice = dir.appendingPathComponent("voice.wav")
        try wav(quiet, amplitude: 0); try wav(voice, amplitude: 0.5)
        let comp = AVMutableComposition()
        for (url, type) in [(video, AVMediaType.video), (quiet, .audio), (voice, .audio)] {
            let asset = AVURLAsset(url: url)
            let src = try await asset.loadTracks(withMediaType: type)[0]
            let range = try await src.load(.timeRange)
            try comp.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)!
                .insertTimeRange(range, of: src, at: .zero)
        }
        let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough)!
        ex.outputURL = output; ex.outputFileType = .mov
        await ex.export()
        #expect(ex.status == .completed)
    }

    private func peak(_ url: URL) async throws -> Float {
        let asset = AVURLAsset(url: url)
        var top: Float = 0
        for track in try await asset.loadTracks(withMediaType: .audio) {
            let reader = try AVAssetReader(asset: asset)
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
                                                                               AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false])
            reader.add(out); reader.startReading()
            while let sb = out.copyNextSampleBuffer() {
                guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
                var bytes = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count * 4, destination: &bytes)
                top = max(top, bytes.map(abs).max() ?? 0)
            }
        }
        return top
    }

    /// 录屏同时录了系统声音和麦克风：压缩后麦克风的声音还在
    @Test func compressKeepsEveryAudioTrack() async throws {
        let d = try tempDir()
        let silent = d.appendingPathComponent("v.mov"), src = d.appendingPathComponent("rec.mov")
        try await Self.makeVideo(silent, w: 320, h: 240, frames: 60)
        try await Self.addTwoAudioTracks(to: silent, output: src)
        let out = try await MediaConverter.compressVideo(src, box: nil, requireSmaller: false)
        let p = try await peak(out)
        #expect(p > 0.2, "\(p)")
    }

    // MARK: - 识别文件

    @Test func kinds() {
        #expect(MediaConverter.kind(of: URL(fileURLWithPath: "/a/IMG_1.HEIC")) == .image)
        #expect(MediaConverter.kind(of: URL(fileURLWithPath: "/a/b.png")) == .image)
        #expect(MediaConverter.kind(of: URL(fileURLWithPath: "/a/b.mov")) == .video)
        #expect(MediaConverter.kind(of: URL(fileURLWithPath: "/a/b.mp4")) == .video)
        #expect(MediaConverter.kind(of: URL(fileURLWithPath: "/a/b.pdf")) == nil)
        #expect(MediaConverter.kind(of: URL(fileURLWithPath: "/a/b.txt")) == nil)
    }

    // MARK: - 输出文件名：放在原文件旁边，绝不覆盖

    @Test func outputNameNeverOverwrites() throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("photo.png")
        try Data().write(to: src)
        #expect(MediaConverter.outputURL(for: src, ext: "jpg").lastPathComponent == "photo.jpg")
        // 同格式压缩会撞上原文件 → photo 2.png
        #expect(MediaConverter.outputURL(for: src, ext: "png").lastPathComponent == "photo 2.png")
        try Data().write(to: d.appendingPathComponent("photo 2.png"))
        #expect(MediaConverter.outputURL(for: src, ext: "png").lastPathComponent == "photo 3.png")
    }

    // MARK: - 图片

    @Test func pngToJPEGWithResize() throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("big.png")
        try makePNG(src, w: 4000, h: 2000)
        let out = try MediaConverter.convertImage(src, options: .init(format: .jpeg, quality: 0.7, maxEdge: 1920))
        #expect(out.lastPathComponent == "big.jpg")
        let info = try #require(imageInfo(out))
        #expect(info.type == UTType.jpeg.identifier)
        #expect(info.w == 1920 && info.h == 960)
        #expect(FileManager.default.fileExists(atPath: src.path), "原文件要留着")
    }

    /// 不比原图大：原图更小就保持原尺寸
    @Test func neverUpscales() throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("small.png")
        try makePNG(src, w: 300, h: 200)
        let out = try MediaConverter.convertImage(src, options: .init(format: .heic, quality: 0.8, maxEdge: 1920))
        let info = try #require(imageInfo(out))
        #expect(info.type == UTType.heic.identifier)
        #expect(info.w == 300 && info.h == 200)
        #expect(out.pathExtension == "heic")
    }

    /// 保持原格式：只压缩、改尺寸，扩展名不变
    @Test func keepFormat() throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("shot.png")
        try makePNG(src, w: 1000, h: 1000)
        let out = try MediaConverter.convertImage(src, options: .init(format: nil, quality: 0.8, maxEdge: 500))
        #expect(out.lastPathComponent == "shot 2.png")
        let info = try #require(imageInfo(out))
        #expect(info.type == UTType.png.identifier && info.w == 500)
    }

    /// 透明 PNG 转 JPG：透明的地方变白，不是黑
    @Test func jpegFlattensTransparencyToWhite() throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("alpha.png")
        try makePNG(src, w: 100, h: 100, transparentRight: true)
        let out = try MediaConverter.convertImage(src, options: .init(format: .jpeg, quality: 0.9, maxEdge: nil))
        let img = try #require(CGImageSourceCreateWithURL(out as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // 取右半边的一个点
        ctx.draw(img, in: CGRect(x: -90, y: -50, width: 100, height: 100))
        #expect(px[0] > 240 && px[1] > 240 && px[2] > 240, "\(px)")
    }

    @Test func unreadableImageThrows() throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("broken.png")
        try Data("not an image".utf8).write(to: src)
        #expect(throws: (any Error).self) { try MediaConverter.convertImage(src, options: .init(format: .jpeg, quality: 0.8, maxEdge: nil)) }
    }

    // MARK: - 视频

    /// 只换容器、不压缩：MOV → MP4，尺寸不变
    @Test func movToMP4() async throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("clip.mov")
        try await Self.makeVideo(src, w: 640, h: 360, frames: 20)
        let out = try await MediaConverter.convertVideo(src, target: .mp4)
        #expect(out.lastPathComponent == "clip.mp4")
        let track = try #require(try await AVURLAsset(url: out).loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 640, height: 360))
    }

    /// 压缩：硬件 HEVC、按质量编码；原尺寸
    @Test func compressKeepsSizeAsHEVC() async throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("rec.mp4")
        try await Self.makeVideo(src, w: 640, h: 360, frames: 20)
        let out = try await MediaConverter.convertVideo(src, target: .compress, requireSmaller: false)
        #expect(out.lastPathComponent == "rec 2.mp4")
        let track = try #require(try await AVURLAsset(url: out).loadTracks(withMediaType: .video).first)
        let fmt = try #require(try await track.load(.formatDescriptions).first)
        #expect(CMFormatDescriptionGetMediaSubType(fmt) == kCMVideoCodecType_HEVC)
        #expect(try await track.load(.naturalSize) == CGSize(width: 640, height: 360))
        #expect(try await AVURLAsset(url: out).load(.duration).seconds > 0.5)
    }

    /// 压缩 · 720p：缩到 1280×720 框里，保持比例
    @Test func compressTo720p() async throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("big.mov")
        try await Self.makeVideo(src, w: 1920, h: 1080, frames: 15)
        let out = try await MediaConverter.convertVideo(src, target: .compress720, requireSmaller: false)
        let track = try #require(try await AVURLAsset(url: out).loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 1280, height: 720))
    }

    /// 缩放尺寸：放进框里、保持比例、偶数、不放大；竖屏视频用竖的框
    @Test func fitSize() {
        #expect(MediaConverter.fit(CGSize(width: 1920, height: 1080), box: 720) == CGSize(width: 1280, height: 720))
        #expect(MediaConverter.fit(CGSize(width: 1080, height: 1920), box: 720) == CGSize(width: 720, height: 1280))
        #expect(MediaConverter.fit(CGSize(width: 1714, height: 1216), box: 1080) == CGSize(width: 1522, height: 1080))
        #expect(MediaConverter.fit(CGSize(width: 640, height: 360), box: 1080) == CGSize(width: 640, height: 360))
        #expect(MediaConverter.fit(CGSize(width: 641, height: 361), box: nil) == CGSize(width: 640, height: 360))
    }

    /// 压缩结果没明显变小（差不到 5%）就不要，原文件已经够小了
    @Test func worthKeeping() {
        #expect(MediaConverter.worthKeeping(original: 1000, output: 900))
        #expect(!MediaConverter.worthKeeping(original: 1000, output: 960))
        #expect(!MediaConverter.worthKeeping(original: 1000, output: 3000))
    }

    @Test func compressThrowsWhenNotSmaller() async throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("tiny.mov")
        try await Self.makeVideo(src, w: 64, h: 64, frames: 10)
        // 64×64 纯色本来就只有几 KB，再压也省不下来
        await #expect(throws: MediaConverter.ConvertError.notSmaller) {
            try await MediaConverter.compressVideo(src, box: nil, requireSmaller: true, minimumSaving: 1.0)
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: d.path)
        #expect(left == ["tiny.mov"], "没要的结果要删掉：\(left)")
    }

    /// 视频转 GIF：帧率、最长边可选，循环播放
    @Test func videoToGIF() async throws {
        let d = try tempDir()
        let src = d.appendingPathComponent("demo.mov")
        try await Self.makeVideo(src, w: 1280, h: 720, frames: 60)
        let out = try await MediaConverter.convertVideo(src, target: .gif, gif: .init(fps: 5, maxEdge: 480))
        #expect(out.lastPathComponent == "demo.gif")
        let s = try #require(CGImageSourceCreateWithURL(out as CFURL, nil))
        #expect(CGImageSourceGetType(s) as String? == UTType.gif.identifier)
        // 2 秒 × 5 帧
        #expect((9...11).contains(CGImageSourceGetCount(s)), "\(CGImageSourceGetCount(s))")
        let p = try #require(CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])
        #expect(p[kCGImagePropertyPixelWidth] as? Int == 480)
        #expect(p[kCGImagePropertyPixelHeight] as? Int == 270)
        let frame = p[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        #expect(abs((frame?[kCGImagePropertyGIFDelayTime] as? Double ?? 0) - 0.2) < 0.01)
        let gif = (CGImageSourceCopyProperties(s, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        #expect(gif?[kCGImagePropertyGIFLoopCount] as? Int == 0)
    }

    /// GIF 的帧时间：按帧率均匀取，不超过视频长度
    @Test func gifFrameTimes() {
        let t = MediaConverter.gifFrameTimes(duration: 1.0, fps: 10)
        #expect(t.count == 10)
        #expect(t.first == 0)
        #expect(t.allSatisfy { $0 < 1.0 })
        #expect(MediaConverter.gifFrameTimes(duration: 0, fps: 10) == [0])
    }
}

/// 转换窗口的模型：拖进来的文件分类、去重，按类型显示对应的选项
@MainActor
struct ConvertModelTests {
    @Test func addFiltersAndDedupes() {
        let m = ConvertModel()
        m.add([URL(fileURLWithPath: "/a/1.png"), URL(fileURLWithPath: "/a/2.mov"), URL(fileURLWithPath: "/a/3.pdf"), URL(fileURLWithPath: "/a/1.png")])
        #expect(m.items.map(\.url.lastPathComponent) == ["1.png", "2.mov"])
        #expect(m.hasImages && m.hasVideos)
        #expect(m.skipped == 1)
        m.clear()
        #expect(m.items.isEmpty && !m.hasImages && !m.hasVideos)
    }

    /// 「选择文件…」从哪个文件夹开始：已有文件所在的文件夹 → 上次选的 → 下载
    @Test func chooserStartDirectory() {
        let home = URL(fileURLWithPath: "/Users/u")
        let m = ConvertModel()
        #expect(m.startDirectory(last: nil, home: home).path == "/Users/u/Downloads")
        #expect(m.startDirectory(last: URL(fileURLWithPath: "/Users/u/Pictures"), home: home).path == "/Users/u/Pictures")
        m.add([URL(fileURLWithPath: "/Users/u/Desktop/a.png")])
        #expect(m.startDirectory(last: URL(fileURLWithPath: "/Users/u/Pictures"), home: home).path == "/Users/u/Desktop")
    }

    /// 窗口按内容调整高度时顶边不动（往下长、往上缩），不然标题栏会跳
    @Test func panelResizeKeepsTop() {
        let r = ConvertPanel.frame(fitting: CGSize(width: 440, height: 500), current: NSRect(x: 100, y: 300, width: 440, height: 260))
        #expect(r == NSRect(x: 100, y: 60, width: 440, height: 500))
    }

    /// 底部的「共省下」：只算变小的；变大的不倒扣
    @Test func savedBytes() {
        #expect(ConvertModel.saved([(1000, 300), (500, 800), (200, nil)]) == 700)
        #expect(ConvertModel.saved([]) == 0)
    }

    /// 转完显示体积变化：变小绿色、变大橙色；差不多不显示
    @Test func sizeChange() {
        #expect(ConvertRow.change(from: 1000, to: 380) == "-62%")
        #expect(ConvertRow.change(from: 1000, to: 2300) == "+130%")
        #expect(ConvertRow.change(from: 1000, to: 1004) == nil)
        #expect(ConvertRow.change(from: nil, to: 10) == nil)
        #expect(ConvertRow.change(from: 0, to: 10) == nil)
    }

    /// 压缩没变小：标成「已经够小」，不算失败
    @Test func notSmallerIsSkipped() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let src = d.appendingPathComponent("tiny.mov")
        try await MediaConverterTests.makeVideo(src, w: 64, h: 64, frames: 10)
        let m = ConvertModel()
        m.add([src])
        #expect(m.videoTarget == .compress, "默认压缩")
        m.minimumSaving = 1.0
        await m.run()
        if case .skipped = m.items[0].state {} else { Issue.record("\(m.items[0].state)") }
        #expect(m.outputs.isEmpty)
    }

    /// 转换中把还在排队的移出列表：不能崩，剩下的照常转完
    @Test func removingWaitingItemWhileRunning() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let video = d.appendingPathComponent("a.mov")
        try await MediaConverterTests.makeVideo(video, w: 320, h: 240, frames: 60)
        let copies = try ["b", "c"].map { n in
            let u = d.appendingPathComponent("\(n).mov")
            try FileManager.default.copyItem(at: video, to: u)
            return u
        }
        let m = ConvertModel()
        m.add([video] + copies)
        m.videoTarget = .gif
        let run = Task { await m.run() }
        while m.items[0].state != .working { await Task.yield() }
        m.remove(m.items[1].id)
        await run.value
        #expect(m.items.map(\.url.lastPathComponent) == ["a.mov", "c.mov"])
        #expect(m.items.allSatisfy { $0.state == .done })
    }

    @Test func runConvertsAndReportsSizes() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let png = d.appendingPathComponent("a.png")
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let dest = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        let broken = d.appendingPathComponent("b.jpg")
        try Data("x".utf8).write(to: broken)

        let m = ConvertModel()
        m.add([png, broken])
        m.imageFormat = .jpeg
        await m.run()
        #expect(m.items[0].output?.lastPathComponent == "a.jpg")
        if case .done = m.items[0].state {} else { Issue.record("\(m.items[0].state)") }
        if case .failed = m.items[1].state {} else { Issue.record("\(m.items[1].state)") }
        #expect(!m.running)
        #expect(m.outputs.count == 1)
        #expect(m.finished == 2, "成功和失败都算处理完")
    }
}

/// 访达右键「服务 → 用 Knot 转换格式」
@MainActor
struct ConvertServiceTests {
    @Test func providerPassesFiles() {
        var got: [URL] = []
        let p = ConvertService { got = $0 }
        let pb = NSPasteboard(name: .init("knot-test-\(UUID().uuidString)"))
        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: "/tmp/a.png") as NSURL, URL(fileURLWithPath: "/tmp/b.mov") as NSURL])
        var err: NSString?
        p.convertFiles(pb, userData: "", error: &err)
        #expect(got.map(\.lastPathComponent) == ["a.png", "b.mov"])
        #expect(err == nil)
    }

    /// Info.plist 里登记的服务名要和 provider 的方法名对得上，不然菜单点了没反应
    @Test func infoPlistDeclaresService() throws {
        let services = try #require(Bundle.main.object(forInfoDictionaryKey: "NSServices") as? [[String: Any]])
        let s = try #require(services.first { $0["NSMessage"] as? String == "convertFiles" })
        #expect(ConvertService.instancesRespond(to: NSSelectorFromString("convertFiles:userData:error:")))
        #expect((s["NSSendFileTypes"] as? [String])?.contains("public.movie") == true)
        #expect(s["NSRequiredContext"] != nil, "不写这一项，新服务默认是关着的")
    }
}
