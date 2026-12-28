import AppKit
import AVFoundation
import ScreenCaptureKit

/// 录屏的坐标换算（纯函数）
enum RecordGeometry {
    /// 缩到 1 倍：Retina 屏按 1 倍像素录
    static func outputScale(screen: CGFloat, downscale: Bool) -> CGFloat { downscale ? 1 : screen }

    /// 全局 AppKit 坐标（左下原点）的选区 → 这块屏内左上原点的点坐标（SCStreamConfiguration.sourceRect 要的）
    static func sourceRect(selection: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: selection.minX - screenFrame.minX, y: screenFrame.maxY - selection.maxY,
               width: selection.width, height: selection.height)
    }

    /// 像素尺寸，向下取偶数（H.264 要求），最小 2
    static func pixelSize(_ size: CGSize, scale: CGFloat) -> (Int, Int) {
        func even(_ v: CGFloat) -> Int { max(2, Int((v * scale).rounded(.down)) / 2 * 2) }
        return (even(size.width), even(size.height))
    }
}

/// 录什么
enum RecordTarget {
    /// 某块屏上的一块区域（selection 是全局 AppKit 坐标）
    case region(displayID: CGDirectDisplayID, selection: CGRect, screenFrame: CGRect, scale: CGFloat)
    /// 单个窗口（被挡住、移动都跟着录）
    case window(CGWindowID, scale: CGFloat)
}

extension RecordTarget: Equatable {
    /// 选中的窗口在开录时找不到（窗口被关、换了编号、不在当前桌面）：改录同一块区域
    static func fallback(after error: Error, from target: RecordTarget, region: RecordTarget) -> RecordTarget? {
        guard case .window = target, case CaptureError.windowNotFound? = error as? CaptureError else { return nil }
        return region
    }
}

/// 用 ScreenCaptureKit 录屏，自己写 mp4（见 StreamFileWriter）
@MainActor
final class ScreenRecorder {
    private(set) var isRecording = false
    private(set) var startedAt: Date?
    private var hostStart: CMTime = .zero
    private var clock = PauseClock()
    var isPaused: Bool { clock.isPaused }

    /// 已经录了多少秒（不算暂停）
    var elapsedSeconds: Int {
        guard isRecording else { return 0 }
        return Int(clock.elapsed(since: hostStart, now: CMClockGetTime(CMClockGetHostTimeClock())).seconds)
    }

    func pause() {
        guard isRecording, !clock.isPaused else { return }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        clock.pause(at: now)
        writer?.pause(at: now)
    }

    func resume() {
        guard isRecording, clock.isPaused else { return }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        clock.resume(at: now)
        writer?.resume(at: now)
    }
    private var stream: SCStream?
    private var writer: StreamFileWriter?
    private var monitor: StreamMonitor?
    /// 录到一半停了：系统停了画面（拔显示器、在菜单栏点了停止共享），或文件写不下去了（硬盘满）
    var onInterrupted: ((Error?) -> Void)?
    private var url: URL?

    nonisolated static func fileName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return String(localized: "录屏 \(f.string(from: date)).mp4")
    }

    nonisolated static func elapsedText(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// excluding：不要录进去的自己的窗口（录制边框）
    /// 和录哪块无关的选项
    nonisolated static func applyOptions(_ config: SCStreamConfiguration, systemAudio: Bool, microphone: Bool, showClicks: Bool) {
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.showsCursor = true
        config.queueDepth = 6
        config.pixelFormat = kCVPixelFormatType_32BGRA
        // 不设的话按屏幕自己的色彩空间送（MacBook 是 P3），和文件里写的标记对不上，颜色会偏。标记见 StreamFileWriter
        config.colorSpaceName = CGColorSpace.sRGB
        config.capturesAudio = systemAudio
        config.excludesCurrentProcessAudio = true
        if #available(macOS 15, *) {
            config.showMouseClicks = showClicks
            config.captureMicrophone = microphone
        }
    }

    /// 录麦克风、显示鼠标点击要 macOS 15
    nonisolated static var supportsMicAndClicks: Bool {
        if #available(macOS 15, *) { return true }
        return false
    }

    func start(_ target: RecordTarget, to url: URL, systemAudio: Bool, microphone wantMic: Bool, showClicks: Bool, excluding: [CGWindowID]) async throws {
        let microphone = wantMic && Self.supportsMicAndClicks
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let config = SCStreamConfiguration()
        let filter: SCContentFilter
        switch target {
        case .region(let displayID, let selection, let frame, let scale):
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { throw CaptureError.windowNotFound }
            let skip = content.windows.filter { excluding.contains($0.windowID) }
            filter = SCContentFilter(display: display, excludingWindows: skip)
            config.sourceRect = RecordGeometry.sourceRect(selection: selection, screenFrame: frame)
            (config.width, config.height) = RecordGeometry.pixelSize(selection.size, scale: scale)
        case .window(let id, let scale):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.windowNotFound }
            filter = SCContentFilter(desktopIndependentWindow: window)
            (config.width, config.height) = RecordGeometry.pixelSize(window.frame.size, scale: scale)
            config.ignoreShadowsSingleWindow = true
        }
        Self.applyOptions(config, systemAudio: systemAudio, microphone: microphone, showClicks: showClicks)

        let w = try StreamFileWriter(url: url, width: config.width, height: config.height, systemAudio: systemAudio, microphone: microphone)
        let m = StreamMonitor { [weak self, weak w] error in
            Task { @MainActor in
                guard let self, self.isRecording, self.writer === w else { return }   // 不是正在录的这一段就不管
                self.onInterrupted?(error)
            }
        }
        w.onFailure = { m.onStop($0) }
        let s = SCStream(filter: filter, configuration: config, delegate: m)
        try s.addStreamOutput(w, type: .screen, sampleHandlerQueue: w.queue)
        if systemAudio { try s.addStreamOutput(w, type: .audio, sampleHandlerQueue: w.queue) }
        if microphone, #available(macOS 15, *) { try s.addStreamOutput(w, type: .microphone, sampleHandlerQueue: w.queue) }
        try await s.startCapture()
        stream = s
        writer = w
        monitor = m
        self.url = url
        startedAt = Date()
        hostStart = CMClockGetTime(CMClockGetHostTimeClock())
        clock = PauseClock()
        isRecording = true
    }

    /// 停止并等文件写完，返回文件地址
    func stop() async -> URL? {
        guard isRecording, let s = stream, let w = writer else { return nil }
        // 先交出来再等：收尾要一会儿，这期间可能已经开始录下一段了
        let url = url
        isRecording = false
        stream = nil
        writer = nil
        monitor = nil
        self.url = nil
        startedAt = nil
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        try? await s.stopCapture()
        if await w.finish(at: end) { return url }
        // 没能正常收尾（硬盘满）：已经落盘的部分能播就留着
        guard let url, (try? await AVURLAsset(url: url).load(.isPlayable)) == true else { return nil }
        return url
    }
}

private final class StreamMonitor: NSObject, SCStreamDelegate, Sendable {
    let onStop: @Sendable (Error?) -> Void
    init(onStop: @escaping @Sendable (Error?) -> Void) { self.onStop = onStop }
    func stream(_ stream: SCStream, didStopWithError error: any Error) { onStop(error) }
}

/// mp4 → GIF：装了 ffmpeg 就用它（调色板两步法，体积小、颜色不糊），没装就用系统自带的方式转
enum GIFExporter {
    static func arguments(input: URL, output: URL) -> [String] {
        ["-y", "-i", input.path,
         "-vf", "fps=12,scale='min(960,iw)':-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4",
         "-loop", "0", output.path]
    }

    static var ffmpegPath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", home + "/.local/bin/ffmpeg"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func export(_ input: URL) async throws -> URL {
        guard let ffmpeg = ffmpegPath else { return try await MediaConverter.makeGIF(input) }
        let out = input.deletingPathExtension().appendingPathExtension("gif")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ffmpeg)
        p.arguments = arguments(input: input, output: out)
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { c in
            p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
        guard status == 0 else { throw TranslationError.service(String(localized: "ffmpeg 转换失败（\(status)）")) }
        return out
    }
}
