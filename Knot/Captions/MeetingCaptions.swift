import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI

/// 会议字幕：听电脑里播放的声音（会议软件里对方的声音），英文实时转文字，整句翻成中文
@MainActor
final class MeetingCaptions {
    let model = CaptionsModel()
    private(set) var isRunning = false
    var onChange: () -> Void = {}
    private var session: AnyObject?
    private var panel: CaptionsPanel?

    static var isSupported: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    func toggle() { isRunning ? stop() : start() }

    func start() {
        guard !isRunning else { return }
        guard #available(macOS 26, *) else {
            ScriptAlert.show(String(localized: "会议字幕需要 macOS 26 或更新"))
            return
        }
        guard Permissions.screenRecording else {
            Permissions.request(.screenRecording)
            return
        }
        isRunning = true
        model.reset()
        model.status = String(localized: "正在准备…")
        let p = panel ?? CaptionsPanel(model: model, close: { [weak self] in self?.stop() })
        panel = p
        p.showAtBottom()
        onChange()
        knotLog("captions start")
        let s = CaptionsSession(model: model)
        session = s
        Task {
            do {
                try await s.start()
                if self.model.lines.isEmpty, self.model.partial.isEmpty { self.model.status = String(localized: "正在听电脑里的声音…") }
            } catch {
                knotLog("captions failed: \(error.localizedDescription)", level: "error")
                self.model.status = String(localized: "没能开始：\(error.localizedDescription)")
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        if #available(macOS 26, *), let s = session as? CaptionsSession { Task { await s.stop() } }
        session = nil
        panel?.orderOut(nil)
        onChange()
        knotLog("captions stop")
    }
}

/// 一次字幕：抓系统声音 → 识别 → 翻译
@available(macOS 26, *)
@MainActor
private final class CaptionsSession {
    private let model: CaptionsModel
    private var transcriber: LiveTranscriber?
    private var tap: SystemAudioTap?
    private let translator = AppleTranslationEngine()
    private let source = Locale.Language(identifier: "en")
    private let target = Locale.Language(identifier: "zh-Hans")

    init(model: CaptionsModel) { self.model = model }

    func start() async throws {
        let (t, format) = try await LiveTranscriber.prepare(locale: Locale(identifier: "en_US"))
        let lt = LiveTranscriber(transcriber: t, format: format)
        transcriber = lt
        try await lt.start { [weak self] text, isFinal in
            Task { @MainActor in self?.receive(text, isFinal: isFinal) }
        }
        let tap = SystemAudioTap { [weak lt] buffer in lt?.append(buffer) }
        self.tap = tap
        try await tap.start()
    }

    private func receive(_ text: String, isFinal: Bool) {
        guard let id = model.apply(text, isFinal: isFinal) else { return }
        let english = model.lines.last?.english ?? text
        Task {
            do {
                var last = ""
                for try await p in translator.translate(english, from: source, to: target) { last = p }
                model.setTranslation(id, last)
            } catch {
                if case TranslationError.languagePackNotInstalled? = error as? TranslationError {
                    model.status = String(localized: "英译中语言包还没下载：设置 → 翻译 → 系统翻译 里下载")
                } else {
                    knotLog("captions translate failed: \(error.localizedDescription)", level: "warn")
                }
            }
        }
    }

    func stop() async {
        await tap?.stop()
        tap = nil
        await transcriber?.cancel()
        transcriber = nil
    }
}

/// 用录屏接口只抓系统声音（不含 Knot 自己的声音）；画面只要 2×2、1 帧/秒，几乎不占资源
@available(macOS 26, *)
private final class SystemAudioTap: NSObject, SCStreamOutput, @unchecked Sendable {
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "knot.captions.audio")
    private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void

    init(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) { self.onBuffer = onBuffer }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw CaptureError.windowNotFound }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 1
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: nil)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid, let pcm = Self.pcm(sb) else { return }
        onBuffer(pcm)
    }

    static func pcm(_ sb: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let desc = CMSampleBufferGetFormatDescription(sb),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc),
              let format = AVAudioFormat(streamDescription: asbd) else { return nil }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sb))
        guard frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        pcm.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(frames), into: pcm.mutableAudioBufferList)
        return status == noErr ? pcm : nil
    }
}

/// 屏幕下方的字幕条：不抢焦点，所有桌面都在，可以拖动
final class CaptionsPanel: NSPanel {
    init(model: CaptionsModel, close: @escaping () -> Void) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 170), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = NSHostingView(rootView: CaptionsView(model: model, close: close))
    }

    override var canBecomeKey: Bool { false }

    func showAtBottom() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            setFrameOrigin(NSPoint(x: vf.midX - frame.width / 2, y: vf.minY + 60))
        }
        orderFrontRegardless()
    }
}

struct CaptionsView: View {
    @ObservedObject var model: CaptionsModel
    var close: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.english).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                    Text(line.chinese ?? "…").font(.system(size: 20, weight: .medium)).foregroundStyle(.white).lineLimit(2)
                }
            }
            if !model.partial.isEmpty {
                Text(model.partial).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            } else if let status = model.status, model.lines.isEmpty {
                Text(status).font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
            } else if let status = model.status {
                Text(status).font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(width: 760, height: 170, alignment: .bottomLeading)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.72)))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.8))
                        .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.15)))
                }
                .buttonStyle(.plain).padding(8).help(String(localized: "关闭会议字幕"))
            }
        }
        .onHover { hover = $0 }
    }
}
