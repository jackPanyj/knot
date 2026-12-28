import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// 格式转换：图片用 ImageIO，视频用 AVFoundation，都是系统自带，不需要 ffmpeg。
/// 结果放在原文件旁边，名字撞了就加「 2」「 3」，绝不覆盖原文件。
enum MediaConverter {
    enum Kind: Equatable, Sendable { case image, video }

    enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
        case jpeg, png, heic
        var id: String { rawValue }
        var type: UTType { switch self { case .jpeg: .jpeg; case .png: .png; case .heic: .heic } }
        var ext: String { switch self { case .jpeg: "jpg"; case .png: "png"; case .heic: "heic" } }
        var title: String { switch self { case .jpeg: "JPG"; case .png: "PNG"; case .heic: "HEIC" } }
        /// PNG 无损，没有「质量」可调
        var lossy: Bool { self != .png }
    }

    struct ImageOptions: Equatable, Sendable {
        /// nil = 保持原格式
        var format: ImageFormat?
        /// 0～1，只对 JPG / HEIC 有用
        var quality: Double
        /// 最长边像素；nil = 原尺寸。原图更小就不放大
        var maxEdge: Int?
    }

    enum VideoTarget: String, CaseIterable, Identifiable, Sendable {
        case compress, compress1080, compress720, mp4, gif, subtitles
        /// 字幕靠 macOS 26 的离线语音识别，旧系统上不列出来
        static var available: [VideoTarget] {
            if #available(macOS 26, *) { return allCases }
            return allCases.filter { $0 != .subtitles }
        }
        var id: String { rawValue }
        var title: String {
            switch self {
            case .compress: String(localized: "压缩（推荐）")
            case .compress1080: String(localized: "压缩 · 1080p")
            case .compress720: String(localized: "压缩 · 720p")
            case .mp4: String(localized: "转 MP4（不压缩）")
            case .gif: "GIF"
            case .subtitles: String(localized: "字幕文件（SRT）")
            }
        }
        /// 压缩时缩到的框（短边）；nil = 原尺寸
        var box: Int? {
            switch self {
            case .compress1080: 1080
            case .compress720: 720
            default: nil
            }
        }
    }

    /// 视频转 GIF 的帧率和最长边（Gifski 默认也是 10 帧）
    struct GIFOptions: Equatable, Sendable {
        var fps = 10
        var maxEdge = 720
        static let standard = GIFOptions()
        static let fpsChoices = [5, 10, 15, 20]
        static let edgeChoices = [480, 720, 960]
    }

    enum ConvertError: LocalizedError, Equatable {
        case unreadable, cannotWrite, notSmaller, exportFailed(String)
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "读不出这个文件")
            case .cannotWrite: String(localized: "写不了这个格式")
            case .notSmaller: String(localized: "已经够小了，压缩省不下空间")
            case .exportFailed(let m): String(localized: "转换失败：\(m)")
            }
        }
    }

    /// 压缩至少要省下这么多，不然留着原文件就好（Clop 也是压大了就丢掉）
    static let defaultMinimumSaving = 0.05
    /// 硬件编码按质量压（0～1），同 Clop 的 hevc_videotoolbox -q:v 40～50；录屏实测 -80%，文字看不出差别
    static let compressQuality = 0.5

    static func kind(of url: URL) -> Kind? {
        guard let t = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if t.conforms(to: .image) && !t.conforms(to: .pdf) { return .image }
        if t.conforms(to: .movie) { return .video }
        return nil
    }

    /// 原文件旁边的输出路径：photo.jpg、photo 2.jpg、photo 3.jpg…
    static func outputURL(for input: URL, ext: String, fm: FileManager = .default) -> URL {
        let dir = input.deletingLastPathComponent()
        let base = input.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let name = n == 1 ? "\(base).\(ext)" : "\(base) \(n).\(ext)"
            let url = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    // MARK: - 图片

    static func convertImage(_ url: URL, options: ImageOptions) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else {
            throw ConvertError.unreadable
        }
        // 目标格式：保持原格式时，系统写不了的（比如 WebP）退回 JPG
        let srcType = (CGImageSourceGetType(src) as String?).flatMap(UTType.init)
        let writable = Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        let type: UTType
        let ext: String
        if let f = options.format {
            type = f.type; ext = f.ext
        } else if let s = srcType, writable.contains(s.identifier) {
            type = s; ext = url.pathExtension.isEmpty ? (s.preferredFilenameExtension ?? "img") : url.pathExtension
        } else {
            type = .jpeg; ext = "jpg"
        }
        // 缩放 + 按 EXIF 方向转正（拍照的竖图不会变横）；不放大
        let edge = min(options.maxEdge ?? max(w, h), max(w, h))
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge,
        ]
        let out = outputURL(for: url, ext: ext)
        // 动图、多页 TIFF：保持原格式时每一帧都要留着
        if options.format == nil, type == srcType, [.gif, .png, .tiff].contains(type), CGImageSourceGetCount(src) > 1 {
            try writeAllFrames(src, type: type, thumbOpts: thumbOpts, to: out)
            return out
        }
        guard var image = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { throw ConvertError.unreadable }
        // JPG 没有透明：铺白底，不然透明的地方会变黑
        if type == .jpeg, hasAlpha(image), let flat = flatten(image) { image = flat }

        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, type.identifier as CFString, 1, nil) else { throw ConvertError.cannotWrite }
        var destOpts: [CFString: Any] = [:]
        if type != .png { destOpts[kCGImageDestinationLossyCompressionQuality] = min(max(options.quality, 0.05), 1) }
        CGImageDestinationAddImage(dest, image, destOpts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: out)
            throw ConvertError.cannotWrite
        }
        return out
    }

    /// 逐帧缩放再写回去，带上每帧停多久、循环几次
    private static func writeAllFrames(_ src: CGImageSource, type: UTType, thumbOpts: [CFString: Any], to out: URL) throws {
        let count = CGImageSourceGetCount(src)
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, type.identifier as CFString, count, nil) else { throw ConvertError.cannotWrite }
        let animation: CFString? = type == .gif ? kCGImagePropertyGIFDictionary : type == .png ? kCGImagePropertyPNGDictionary : nil
        func animationProps(_ props: CFDictionary?) -> CFDictionary? {
            guard let animation, let d = (props as? [CFString: Any])?[animation] else { return nil }
            return [animation: d] as CFDictionary
        }
        if let p = animationProps(CGImageSourceCopyProperties(src, nil)) { CGImageDestinationSetProperties(dest, p) }
        var ok = true
        for i in 0..<count where ok {
            autoreleasepool {
                guard let frame = CGImageSourceCreateThumbnailAtIndex(src, i, thumbOpts as CFDictionary) else { ok = false; return }
                CGImageDestinationAddImage(dest, frame, animationProps(CGImageSourceCopyPropertiesAtIndex(src, i, nil)))
            }
        }
        guard ok, CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: out)
            throw ok ? ConvertError.cannotWrite : ConvertError.unreadable
        }
    }

    private static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    private static func flatten(_ image: CGImage) -> CGImage? {
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space.model == .rgb ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(r)
        ctx.draw(image, in: r)
        return ctx.makeImage()
    }

    // MARK: - 视频

    static func convertVideo(_ url: URL, target: VideoTarget, gif: GIFOptions = .standard, requireSmaller: Bool = true,
                             minimumSaving: Double = defaultMinimumSaving) async throws -> URL {
        switch target {
        case .gif: return try await makeGIF(url, options: gif)
        case .mp4: return try await remux(url)
        case .subtitles:
            guard #available(macOS 26, *) else { throw Subtitles.Failure.needsNewerSystem }
            return try await SubtitleMaker.make(url, options: .standard()) { _ in }.url
        case .compress, .compress1080, .compress720:
            return try await compressVideo(url, box: target.box, requireSmaller: requireSmaller, minimumSaving: minimumSaving)
        }
    }

    /// 只换成 MP4：能原样拷贝就拷贝，不重新编码
    private static func remux(_ url: URL) async throws -> URL {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetPassthrough) else {
            throw ConvertError.exportFailed(String(localized: "不支持这个文件"))
        }
        let out = outputURL(for: url, ext: "mp4")
        session.shouldOptimizeForNetworkUse = true
        do {
            if #available(macOS 15, *) {
                try await session.export(to: out, as: .mp4)
            } else {
                session.outputURL = out
                session.outputFileType = .mp4
                await session.export()
                if session.status != .completed { throw session.error ?? ConvertError.exportFailed(String(localized: "不支持这个文件")) }
            }
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw ConvertError.exportFailed(error.localizedDescription)
        }
        return out
    }

    /// 放进 box×(box*16/9) 的框里（竖屏就竖着放），保持比例、取偶数、不放大
    static func fit(_ size: CGSize, box: Int?) -> CGSize {
        var w = size.width, h = size.height
        if let box, w > 0, h > 0 {
            let short = Double(box), long = Double(box) * 16 / 9
            let (bw, bh) = w >= h ? (long, short) : (short, long)
            let k = min(1, bw / w, bh / h)
            w = (w * k).rounded(); h = (h * k).rounded()
        }
        return CGSize(width: Double(Int(w) / 2 * 2), height: Double(Int(h) / 2 * 2))
    }

    static func worthKeeping(original: Int64, output: Int64, minimumSaving: Double = defaultMinimumSaving) -> Bool {
        Double(output) < Double(original) * (1 - minimumSaving)
    }

    /// 压缩视频：AVAssetReader 解码（顺带按 preferredTransform 转正）→ 硬件 HEVC 按质量编码，声音转 AAC。
    /// 预设（AVAssetExportSession）对录屏几乎压不动，所以自己编码。
    static func compressVideo(_ url: URL, box: Int?, requireSmaller: Bool, minimumSaving: Double = defaultMinimumSaving,
                              quality: Double = compressQuality) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw ConvertError.unreadable }
        let (natural, transform, fps, range) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate, .timeRange)
        let shown = natural.applying(transform)
        let src = CGSize(width: abs(shown.width), height: abs(shown.height))
        let size = fit(src, box: box)
        guard size.width >= 2, size.height >= 2 else { throw ConvertError.unreadable }
        let audio = try await asset.loadTracks(withMediaType: .audio)

        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw ConvertError.unreadable }
        // 只读视频轨道那段：文件总长可能比视频轨道长，读过头会卡住（Gifski #119）
        reader.timeRange = range
        let vOut = AVAssetReaderVideoCompositionOutput(videoTracks: [video], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        vOut.videoComposition = try await AVVideoComposition.videoComposition(withPropertiesOf: asset)
        vOut.alwaysCopiesSampleData = false
        reader.add(vOut)

        let out = outputURL(for: url, ext: "mp4")
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: out, fileType: .mp4) } catch { throw ConvertError.cannotWrite }
        writer.shouldOptimizeForNetworkUse = true
        var props: [String: Any] = [AVVideoQualityKey: min(max(quality, 0.05), 1), AVVideoMaxKeyFrameIntervalDurationKey: 4]
        if fps > 0 { props[AVVideoExpectedSourceFrameRateKey] = fps }
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: props,
        ])
        vIn.expectsMediaDataInRealTime = false
        writer.add(vIn)
        // 声音：读出来是 PCM，写成 AAC；读写两头都加得上才要（读了不写会把读取卡住）
        var aOut: AVAssetReaderOutput?
        var aIn: AVAssetWriterInput?
        if let first = audio.first {
            // 录屏的系统声音和麦克风是两条轨道：混成一条，不然会丢掉麦克风
            let pcm: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM]
            let o: AVAssetReaderOutput = audio.count > 1 ? AVAssetReaderAudioMixOutput(audioTracks: audio, audioSettings: pcm)
                : AVAssetReaderTrackOutput(track: first, outputSettings: pcm)
            o.alwaysCopiesSampleData = false
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000, AVEncoderBitRateKey: 128_000])
            i.expectsMediaDataInRealTime = false
            if reader.canAdd(o), writer.canAdd(i) { reader.add(o); writer.add(i); aOut = o; aIn = i }
        }

        guard reader.startReading(), writer.startWriting() else {
            discard(out)
            throw ConvertError.exportFailed(reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "")
        }
        writer.startSession(atSourceTime: range.start)
        // 声音和画面要同时喂，不然一边写满了会卡住另一边
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(vOut, vIn)]
        if let aOut, let aIn { pairs.append((aOut, aIn)) }
        await pump(pairs)
        await writer.finishWriting()
        guard reader.status == .completed, writer.status == .completed else {
            discard(out)
            throw ConvertError.exportFailed(writer.error?.localizedDescription ?? reader.error?.localizedDescription ?? "")
        }
        if requireSmaller {
            let a = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let b = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if !worthKeeping(original: Int64(a), output: Int64(b), minimumSaving: minimumSaving) {
                discard(out)
                throw ConvertError.notSmaller
            }
        }
        return out
    }

    /// 体积变化：-62% / +130%；差不多（±1% 以内）就不显示
    static func sizeChange(from a: Int64?, to b: Int64?) -> String? {
        guard let a, let b, a > 0 else { return nil }
        let pct = Int((Double(b - a) / Double(a) * 100).rounded())
        guard abs(pct) >= 1 else { return nil }
        return pct > 0 ? "+\(pct)%" : "\(pct)%"
    }

    static func sizeText(_ bytes: Int64?) -> String {
        bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—"
    }

    /// 删掉不要的结果，连同写文件时系统留下的「名字.sb-xxxx」临时副本
    static func discard(_ out: URL, fm: FileManager = .default) {
        try? fm.removeItem(at: out)
        let dir = out.deletingLastPathComponent()
        let prefix = out.lastPathComponent + ".sb-"
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasPrefix(prefix) {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    /// 每条轨道在自己的队列上边读边写，全部写完才返回
    private static func pump(_ pairs: [(AVAssetReaderOutput, AVAssetWriterInput)]) async {
        nonisolated(unsafe) let pairs = pairs
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let group = DispatchGroup()
            for (i, (output, input)) in pairs.enumerated() {
                group.enter()
                nonisolated(unsafe) var finished = false
                input.requestMediaDataWhenReady(on: DispatchQueue(label: "knot.convert.track\(i)")) {
                    guard !finished else { return }
                    while input.isReadyForMoreMediaData {
                        guard let buffer = output.copyNextSampleBuffer(), input.append(buffer) else {
                            input.markAsFinished()
                            finished = true
                            group.leave()
                            return
                        }
                    }
                }
            }
            group.notify(queue: .global()) { c.resume() }
        }
    }

    /// 帧时间：按帧率均匀取，最后一帧在视频结束之前
    static func gifFrameTimes(duration: Double, fps: Int) -> [Double] {
        guard duration > 0, fps > 0 else { return [0] }
        let n = max(1, Int((duration * Double(fps)).rounded(.down)))
        return (0..<n).map { Double($0) / Double(fps) }.filter { $0 < duration }
    }

    /// 视频转 GIF：学 Gifski，用 AVAssetReader 一遍顺序读完（比逐帧跳着取快得多），
    /// 视频合成按目标帧率出帧、顺带转正；只读视频轨道那段
    static func makeGIF(_ url: URL, options: GIFOptions = .standard) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw ConvertError.unreadable }
        let (natural, transform, range) = try await video.load(.naturalSize, .preferredTransform, .timeRange)
        let shown = natural.applying(transform)
        let src = CGSize(width: abs(shown.width), height: abs(shown.height))
        let k = min(1, Double(options.maxEdge) / max(src.width, src.height, 1))
        let w = max(2, Int((src.width * k).rounded())), h = max(2, Int((src.height * k).rounded()))
        let fps = max(1, options.fps)
        let times = gifFrameTimes(duration: range.duration.seconds, fps: fps)

        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw ConvertError.unreadable }
        reader.timeRange = range
        let comp = try await AVVideoComposition.videoComposition(withPropertiesOf: asset)
        let mutable = comp.mutableCopy() as! AVMutableVideoComposition
        mutable.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        let vOut = AVAssetReaderVideoCompositionOutput(videoTracks: [video], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        vOut.videoComposition = mutable
        reader.add(vOut)

        let out = outputURL(for: url, ext: "gif")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, times.count, nil) else {
            throw ConvertError.cannotWrite
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / Double(fps)]] as CFDictionary
        guard reader.startReading() else { throw ConvertError.unreadable }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var last: CGImage?
        var next = 0
        // 每个目标时间取它之前最近的一帧，帧数和创建时说的一致。画面不变时录屏好几秒才有一帧，
        // 所以新的一帧来了，先用上一帧补齐中间的时间
        while next < times.count, let sample = vOut.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
            let t = (CMSampleBufferGetPresentationTimeStamp(sample) - range.start).seconds
            while next < times.count, times[next] < t - 0.001, let frame = last {
                CGImageDestinationAddImage(dest, frame, frameProps)
                next += 1
            }
            if let img = scaled(pb, w: w, h: h, space: space) { last = img }
        }
        reader.cancelReading()
        if let frame = last { while next < times.count { CGImageDestinationAddImage(dest, frame, frameProps); next += 1 } }
        guard last != nil, CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: out)
            throw ConvertError.unreadable
        }
        return out
    }

    private static func scaled(_ pb: CVPixelBuffer, w: Int, h: Int, space: CGColorSpace) -> CGImage? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb),
              let src = CGContext(data: base, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let full = src.makeImage(),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(full, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
