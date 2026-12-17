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
        case mp4, mp41080, mp4720, hevc, gif
        var id: String { rawValue }
        var title: String {
            switch self {
            case .mp4: String(localized: "MP4 · 原画质")
            case .mp41080: String(localized: "MP4 · 1080p")
            case .mp4720: String(localized: "MP4 · 720p")
            case .hevc: String(localized: "MP4 · HEVC（体积更小）")
            case .gif: "GIF"
            }
        }
        var preset: String {
            switch self {
            case .mp4, .gif: AVAssetExportPresetHighestQuality
            case .mp41080: AVAssetExportPreset1920x1080
            case .mp4720: AVAssetExportPreset1280x720
            case .hevc: AVAssetExportPresetHEVCHighestQuality
            }
        }
    }

    enum ConvertError: LocalizedError {
        case unreadable, cannotWrite, exportFailed(String)
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "读不出这个文件")
            case .cannotWrite: String(localized: "写不了这个格式")
            case .exportFailed(let m): String(localized: "转换失败：\(m)")
            }
        }
    }

    /// GIF 的帧率和最长边：太大的 GIF 动辄几十 MB
    static let gifFPS = 10
    static let gifMaxEdge = 720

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
        guard var image = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { throw ConvertError.unreadable }
        // JPG 没有透明：铺白底，不然透明的地方会变黑
        if type == .jpeg, hasAlpha(image), let flat = flatten(image) { image = flat }

        let out = outputURL(for: url, ext: ext)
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

    static func convertVideo(_ url: URL, target: VideoTarget) async throws -> URL {
        if target == .gif { return try await makeGIF(url) }
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: target.preset) else {
            throw ConvertError.exportFailed(String(localized: "不支持这个文件"))
        }
        let out = outputURL(for: url, ext: "mp4")
        session.shouldOptimizeForNetworkUse = true
        do {
            try await export(session, to: out)
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw ConvertError.exportFailed(error.localizedDescription)
        }
        return out
    }

    private static func export(_ session: AVAssetExportSession, to out: URL) async throws {
        if #available(macOS 15, *) {
            try await session.export(to: out, as: .mp4)
        } else {
            session.outputURL = out
            session.outputFileType = .mp4
            await session.export()
            if session.status != .completed {
                throw session.error ?? ConvertError.exportFailed(String(localized: "不支持这个文件"))
            }
        }
    }

    /// 抽帧时间：按帧率均匀取，最后一帧在视频结束之前
    static func gifFrameTimes(duration: Double, fps: Int) -> [Double] {
        guard duration > 0, fps > 0 else { return [0] }
        let n = max(1, Int((duration * Double(fps)).rounded(.down)))
        return (0..<n).map { Double($0) / Double(fps) }.filter { $0 < duration }
    }

    static func makeGIF(_ url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite else { throw ConvertError.unreadable }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: gifMaxEdge, height: gifMaxEdge)
        let tol = CMTime(value: 1, timescale: CMTimeScale(gifFPS * 2))
        gen.requestedTimeToleranceBefore = tol
        gen.requestedTimeToleranceAfter = tol

        let times = gifFrameTimes(duration: duration, fps: gifFPS)
        let out = outputURL(for: url, ext: "gif")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, times.count, nil) else {
            throw ConvertError.cannotWrite
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / Double(gifFPS)]] as CFDictionary
        // 帧数要和创建时说的一致：哪一帧取不出来就重复上一帧
        var last: CGImage?
        for t in times {
            try Task.checkCancellation()
            if let image = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image { last = image }
            guard let frame = last else { continue }
            CGImageDestinationAddImage(dest, frame, frameProps)
        }
        guard last != nil, CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: out)
            throw ConvertError.unreadable
        }
        return out
    }
}
