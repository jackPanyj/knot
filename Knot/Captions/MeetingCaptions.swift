import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI

/// 会议字幕：听电脑里播放的声音（会议软件里对方的声音），实时转文字，整句翻译（英译中或中译英）
@MainActor
final class MeetingCaptions {
    let model = CaptionsModel()
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        model.direction = settings.captionDirection
        model.aiCorrect = settings.captionAICorrect
    }

    /// 字幕条上的「AI 纠错」：用你配的 AI 改掉认错的字、给出更好的译文
    func toggleAI() {
        guard CaptionCorrector.pick(settings: settings) != nil else {
            model.status = String(localized: "还没配 AI：设置 → AI 里添加一个服务")
            return
        }
        model.aiCorrect.toggle()
        settings.captionAICorrect = model.aiCorrect
        knotLog("captions ai correct \(model.aiCorrect ? "on" : "off")")
    }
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
        let p = panel ?? CaptionsPanel(model: model, close: { [weak self] in self?.stop() },
                                       switchDirection: { [weak self] in self?.switchDirection() },
                                       toggleMic: { [weak self] in self?.toggleMic() },
                                       toggleAI: { [weak self] in self?.toggleAI() })
        panel = p
        p.showAtBottom()
        onChange()
        startSession()
    }

    /// 字幕条上的麦克风按钮：我说的话也出字幕。默认关：开着麦克风时蓝牙耳机会切到通话音质
    func toggleMic() {
        guard #available(macOS 26, *), isRunning, let s = session as? CaptionsSession else { return }
        if model.micOn {
            model.micOn = false
            Task { await s.stopMic() }
            knotLog("captions mic off")
            return
        }
        Task {
            guard await Self.micAllowed() else {
                self.model.status = String(localized: "没有麦克风权限：系统设置 → 隐私与安全性 → 麦克风 里允许 Knot")
                return
            }
            do {
                self.model.micOn = true
                try await s.startMic()
                knotLog("captions mic on")
                self.model.status = String(localized: "建议戴耳机：外放时对方的声音可能被当成你说的")
                try? await Task.sleep(for: .seconds(6))
                if self.model.status == String(localized: "建议戴耳机：外放时对方的声音可能被当成你说的") { self.model.status = nil }
            } catch {
                self.model.micOn = false
                knotLog("captions mic failed: \(error.localizedDescription)", level: "error")
                self.model.status = String(localized: "麦克风没能打开：\(error.localizedDescription)")
            }
        }
    }

    private static func micAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// 点字幕条上的方向标签：英译中 ⇄ 中译英，记住，正开着就换一路识别重新开始
    func switchDirection() {
        let next = model.direction.toggled
        settings.captionDirection = next
        model.direction = next
        guard isRunning else { return }
        if #available(macOS 26, *), let s = session as? CaptionsSession { Task { await s.stop() } }
        session = nil
        startSession()
    }

    private func startSession() {
        guard #available(macOS 26, *) else { return }
        model.status = String(localized: "正在准备…")
        knotLog("captions start \(model.direction.rawValue)")
        model.aiName = CaptionCorrector.pick(settings: settings).map { "\($0.provider.name) · \($0.model)" }
        if model.aiName == nil { model.aiCorrect = false }
        let s = CaptionsSession(model: model, direction: model.direction, ai: CaptionCorrector.pick(settings: settings))
        session = s
        let withMic = model.micOn
        Task {
            do {
                try await s.start()
                if withMic { try await s.startMic() }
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
        model.micOn = false
        if #available(macOS 26, *), let s = session as? CaptionsSession { Task { await s.stop() } }
        session = nil
        panel?.orderOut(nil)
        onChange()
        knotLog("captions stop")
    }
}

/// 一次字幕：对方（系统声音）和我（麦克风）各一路识别 → 翻译
@available(macOS 26, *)
@MainActor
private final class CaptionsSession {
    private let model: CaptionsModel
    private let direction: CaptionDirection
    private let translator = AppleTranslationEngine()
    private var transcribers: [CaptionsModel.Speaker: LiveTranscriber] = [:]
    private var tap: SystemAudioTap?
    private var mic: MicTap?

    private let ai: (provider: AIProvider, model: String)?

    init(model: CaptionsModel, direction: CaptionDirection, ai: (provider: AIProvider, model: String)?) {
        self.model = model
        self.direction = direction
        self.ai = ai
    }

    func start() async throws {
        startCutter()
        let lt = try await makeTranscriber(for: .them)
        let tap = SystemAudioTap { [weak lt] buffer in lt?.append(buffer) }
        self.tap = tap
        try await tap.start()
    }

    /// 打开麦克风：我说的话也出字幕
    func startMic() async throws {
        guard mic == nil else { return }
        let lt = try await makeTranscriber(for: .me)
        let m = MicTap { [weak lt] buffer in lt?.append(buffer) }
        try m.start()
        mic = m
    }

    func stopMic() async {
        mic?.stop()
        mic = nil
        await transcribers.removeValue(forKey: .me)?.cancel()
        model.clear(.me)
    }

    private func makeTranscriber(for speaker: CaptionsModel.Speaker) async throws -> LiveTranscriber {
        let d = speaker.direction(for: direction)
        let (t, format) = try await LiveTranscriber.prepare(locale: d.speechLocale)
        let lt = LiveTranscriber(transcriber: t, format: format)
        transcribers[speaker] = lt
        try await lt.start { [weak self] text, isFinal in
            Task { @MainActor in self?.receive(text, isFinal: isFinal, speaker: speaker) }
        }
        return lt
    }

    private func receive(_ text: String, isFinal: Bool, speaker: CaptionsModel.Speaker) {
        guard model.direction == direction else { return }   // 已经换了方向，旧的一路晚到的结果不要
        var ids = model.apply(text, isFinal: isFinal, speaker: speaker)
        if speaker == .me { ids = dropEcho(ids) }
        guard !ids.isEmpty else { return }
        let d = speaker.direction(for: direction)
        let pieces = ids.compactMap { id in model.line(id).map { (id, $0.original) } }
        if model.aiCorrect, ai != nil { aiQueue[speaker, default: []] += ids; runAI() }
        Task {
            do {
                // 一句一句翻，前一句先出来
                for (id, original) in pieces {
                    let (source, target) = (d.source, d.target)
                    var last = ""
                    for try await p in translator.translate(original, from: source, to: target) { last = p }
                    guard model.direction == direction else { return }
                    model.setTranslation(id, last)
                }
            } catch {
                if case TranslationError.languagePackNotInstalled? = error as? TranslationError {
                    model.status = String(localized: "翻译语言包还没下载：设置 → 翻译 → 系统翻译 里下载")
                } else {
                    knotLog("captions translate failed: \(error.localizedDescription)", level: "warn")
                }
            }
        }
    }

    /// AI 纠错：同一时间只发一批（claude 命令行每次启动要一两秒），处理中说完的句子攒到下一批
    private var aiQueue: [CaptionsModel.Speaker: [UUID]] = [:]
    private var aiBusy = false
    private var aiFailed = false

    private func runAI() {
        guard !aiBusy, let ai, model.aiCorrect,
              let speaker = aiQueue.first(where: { !$0.value.isEmpty })?.key else { return }
        let ids = Array(aiQueue[speaker, default: []].suffix(6))   // 积压太多只纠最近的
        aiQueue[speaker] = []
        let lines = ids.compactMap { model.line($0)?.original }
        guard lines.count == ids.count, !lines.isEmpty else { runAI(); return }
        let firstIndex = model.lines.firstIndex { $0.id == ids[0] } ?? 0
        let context = model.lines[..<firstIndex].suffix(4).map(\.original)
        let d = speaker.direction(for: direction)
        let system = CaptionCorrector.system(direction: d)
        let prompt = CaptionCorrector.prompt(context: Array(context), lines: lines, direction: d)
        aiBusy = true
        Task { [weak self] in
            let reply = await Self.ask(ai.provider, model: ai.model, system: system, text: prompt)
            guard let self else { return }
            self.aiBusy = false
            if let reply {
                let fixes = CaptionCorrector.parse(reply, count: ids.count)
                for (i, f) in fixes { self.model.applyCorrection(ids[i], fixed: f.fixed, translation: f.translation) }
                if fixes.isEmpty { knotLog("captions ai: reply had no usable lines", level: "warn") }
            } else if !self.aiFailed {
                self.aiFailed = true
                self.model.status = String(localized: "AI 纠错没成功，先用系统翻译")
            }
            self.runAI()
        }
    }

    /// 调一次 AI，最多等 40 秒
    private static func ask(_ p: AIProvider, model: String, system: String, text: String) async -> String? {
        let work = Task { () -> String? in
            var last: String?
            do {
                for try await partial in AIClient.stream(provider: p, model: model, system: system, text: text) { last = partial }
            } catch {
                knotLog("captions ai failed: \(error.localizedDescription)", level: "warn")
                return nil
            }
            return last
        }
        let timer = Task { try? await Task.sleep(for: .seconds(40)); work.cancel() }
        let r = await work.value
        timer.cancel()
        return r
    }

    /// 外放时麦克风会把对方的话也收进来：和对方最近几秒说的大部分重合的「我」，删掉不翻
    private func dropEcho(_ ids: [UUID]) -> [UUID] {
        let since = Date().addingTimeInterval(-8)
        let recent = model.lines.filter { $0.speaker == .them && $0.at >= since }.map(\.original) + [model.partial(.them)].filter { !$0.isEmpty }
        let echo = ids.filter { id in model.line(id).map { EchoFilter.isEcho($0.original, recent: recent) } ?? false }
        guard !echo.isEmpty else { return ids }
        model.remove(echo)
        knotLog("captions: dropped \(echo.count) mic line(s) that echoed the other side")
        return ids.filter { !echo.contains($0) }
    }

    /// 每 0.2 秒看一下：正在说的这句够长、碰到停顿或卡住了，就让识别器在这里定句
    private var cutter: Task<Void, Never>?
    private var draftStarted: [CaptionsModel.Speaker: Date] = [:]
    private var draftChanged: [CaptionsModel.Speaker: (text: String, at: Date)] = [:]
    private var cutAt: [CaptionsModel.Speaker: String] = [:]
    private var cutting: Set<CaptionsModel.Speaker> = []

    private func startCutter() {
        cutter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                self?.checkCuts()
            }
        }
    }

    private func checkCuts() {
        let now = Date()
        for (speaker, lt) in transcribers {
            let text = model.partial(speaker)
            guard !text.isEmpty else { draftStarted[speaker] = nil; draftChanged[speaker] = nil; continue }
            let started = draftStarted[speaker] ?? now
            draftStarted[speaker] = started
            if draftChanged[speaker]?.text != text { draftChanged[speaker] = (text, now) }
            guard cutAt[speaker] != text, !cutting.contains(speaker) else { continue }   // 切过这一版、或上一次还没返回，就等
            let stalled = now.timeIntervalSince(draftChanged[speaker]?.at ?? now)
            if CutPolicy.shouldCut(text: text, held: now.timeIntervalSince(started), quiet: lt.clock.quiet, stalled: stalled) {
                cutAt[speaker] = text
                draftStarted[speaker] = nil
                cutting.insert(speaker)
                Task { [weak self] in
                    await lt.cut()
                    self?.cutting.remove(speaker)
                }
            }
        }
    }

    func stop() async {
        cutter?.cancel()
        cutter = nil
        mic?.stop()
        mic = nil
        await tap?.stop()
        tap = nil
        for t in transcribers.values { await t.cancel() }
        transcribers = [:]
    }
}

/// 麦克风：不开系统的语音处理（它会压低别的声音）；默认输入是蓝牙耳机时改用机身麦克风，耳机不会切到通话音质；
/// 换设备（插拔耳机）时自动重新打开。外放串进来的声音交给 EchoFilter 按文字去掉。
@available(macOS 26, *)
private final class MicTap: @unchecked Sendable {
    private var engine = AVAudioEngine()
    private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void
    private var observer: NSObjectProtocol?
    private var stopped = false

    init(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) { self.onBuffer = onBuffer }

    func start() throws {
        stopped = false
        let (def, inputs) = MicPicker.systemInputs()
        if var id = MicPicker.pick(defaultID: def, inputs: inputs), id != def, let unit = engine.inputNode.audioUnit {
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                              &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            knotLog("captions: mic uses device \(id) instead of bluetooth default (status \(status))")
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw LiveTranscriber.Failure.noFormat }
        let cb = onBuffer
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in cb(buffer) }
        engine.prepare()
        try engine.start()
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
                guard let self, (note.object as? AVAudioEngine) === self.engine else { return }
                self.restart()
            }
        }
    }

    private func restart() {
        guard !stopped else { return }
        knotLog("captions: mic device changed, reopening")
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine = AVAudioEngine()
        do { try start() } catch { knotLog("captions: mic reopen failed: \(error.localizedDescription)", level: "warn") }
    }

    func stop() {
        stopped = true
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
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

/// 屏幕下方的字幕条：不抢焦点，所有桌面都在；可以拖动、拖边缘调大小，位置和大小会记住
final class CaptionsPanel: NSPanel {
    static let autosaveName = "KnotMeetingCaptions"

    init(model: CaptionsModel, close: @escaping () -> Void, switchDirection: @escaping () -> Void, toggleMic: @escaping () -> Void = {},
         toggleAI: @escaping () -> Void = {}) {
        super.init(contentRect: NSRect(origin: .zero, size: CaptionsView.defaultSize),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false   // 用 dragsWindow() 自己拖，两套一起会叠加位移
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        minSize = CaptionsView.minSize
        // 边缘一圈换成调大小的光标、可以拖；无边框窗口系统自带的那套几乎看不出来
        let container = NSView(frame: NSRect(origin: .zero, size: CaptionsView.defaultSize))
        let host = NSHostingView(rootView: CaptionsView(model: model, close: close, switchDirection: switchDirection, toggleMic: toggleMic, toggleAI: toggleAI))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        let handles = ResizeHandlesView(frame: container.bounds)
        handles.autoresizingMask = [.width, .height]
        handles.minSize = CaptionsView.minSize
        handles.onResizeEnd = { [weak self] in self?.saveFrame(usingName: Self.autosaveName) }
        container.addSubview(host)
        container.addSubview(handles)
        contentView = container
    }

    override var canBecomeKey: Bool { false }

    func showAtBottom() {
        if !setFrameUsingName(Self.autosaveName) {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            if let vf = screen?.visibleFrame {
                setFrameOrigin(NSPoint(x: vf.midX - frame.width / 2, y: vf.minY + 60))
            }
        }
        setFrameAutosaveName(Self.autosaveName)
        orderFrontRegardless()
    }
}

struct CaptionsView: View {
    @ObservedObject var model: CaptionsModel
    var close: () -> Void
    var switchDirection: () -> Void = {}
    var toggleMic: () -> Void = {}
    var toggleAI: () -> Void = {}
    @State private var hover = false
    @State private var pulse = false

    static let defaultSize = CGSize(width: 760, height: 300)
    static let minSize = CGSize(width: 420, height: 160)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
        .padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 16)
        .frame(minWidth: Self.minSize.width, maxWidth: .infinity, minHeight: Self.minSize.height, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.08).opacity(0.80), Color(white: 0.02).opacity(0.88)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            ResizeGrip().opacity(hover ? 1 : 0).padding(7).allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
        .dragsWindow()
        .environment(\.colorScheme, .dark)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.red).frame(width: 7, height: 7)
                .opacity(pulse ? 0.35 : 1)
                .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }
            Text("会议字幕").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Button(action: switchDirection) {
                HStack(spacing: 4) {
                    Text(model.direction.label)
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 8.5, weight: .bold)).opacity(hover ? 0.9 : 0.5)
                }
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(hover ? 0.9 : 0.65))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(.white.opacity(hover ? 0.18 : 0.10)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(String(localized: "切换翻译方向：英译中 / 中译英"))
            Button(action: toggleAI) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("AI 纠错")
                }
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(model.aiCorrect ? Self.aiColor : .white.opacity(hover ? 0.9 : 0.6))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(model.aiCorrect ? Self.aiColor.opacity(0.2) : .white.opacity(hover ? 0.18 : 0.10)))
                .overlay(Capsule().strokeBorder(model.aiCorrect ? Self.aiColor.opacity(0.5) : .clear, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(model.aiName.map { String(localized: "用 \($0) 改掉认错的字（多是专业词、人名），并给出更好的译文；每句晚一两秒，会用 AI 额度") }
                  ?? String(localized: "还没配 AI：设置 → AI 里添加一个服务"))
            Button(action: toggleMic) {
                HStack(spacing: 4) {
                    Image(systemName: model.micOn ? "mic.fill" : "mic")
                    Text(model.micOn ? "正在翻译我说的" : "翻译我说的")
                }
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(model.micOn ? Self.meColor : .white.opacity(hover ? 0.9 : 0.6))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(model.micOn ? Self.meColor.opacity(0.2) : .white.opacity(hover ? 0.18 : 0.10)))
                .overlay(Capsule().strokeBorder(model.micOn ? Self.meColor.opacity(0.5) : .clear, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(String(localized: "默认只翻译电脑里播放的声音（对方、视频）；打开后也听麦克风，把你说的话翻译出来。建议戴耳机"))
            if let status = model.status, !model.lines.isEmpty {
                Label(status, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange).lineLimit(1)
            }
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(hover ? 0.85 : 0.4))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(.white.opacity(hover ? 0.14 : 0.06)))
            }
            .buttonStyle(.plain)
            .help(String(localized: "关闭会议字幕"))
        }
    }

    @ViewBuilder private var content: some View {
        if model.lines.isEmpty, !model.hasAnyPartial {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                Text(model.status ?? String(localized: "正在听电脑里的声音…"))
                    .font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.lines.enumerated()), id: \.element.id) { i, line in
                            let newSpeaker = i == 0 || model.lines[i - 1].speaker != line.speaker
                            CaptionBlock(speaker: line.speaker, original: line.original, translated: line.translated,
                                         emphasis: emphasis(at: i), label: showSpeakers && newSpeaker, aiFixed: line.aiFixed)
                                .padding(.top, i == 0 ? 0 : (newSpeaker ? 18 : 10))
                                .id(line.id)
                        }
                        ForEach(livePartials, id: \.self) { sp in
                            let newSpeaker = model.lines.last?.speaker != sp || sp == .me && livePartials.count > 1
                            LiveCaption(speaker: sp, text: model.partial(sp), label: showSpeakers && newSpeaker)
                                .padding(.top, model.lines.isEmpty && sp == livePartials.first ? 0 : (newSpeaker ? 18 : 12))
                        }
                        Color.clear.frame(height: 1).id(Self.bottomID)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
                .onChange(of: model.lines) { scrollToBottom(proxy) }
                .onChange(of: model.partial(.them)) { scrollToBottom(proxy) }
                .onChange(of: model.partial(.me)) { scrollToBottom(proxy) }
                .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
        }
    }

    private var livePartials: [CaptionsModel.Speaker] { [.them, .me].filter { !model.partial($0).isEmpty } }

    /// 越旧越淡：最新一句 1，往上依次变淡
    private func emphasis(at i: Int) -> Double {
        let fromEnd = model.lines.count - 1 - i + (model.hasAnyPartial ? 1 : 0)
        return fromEnd == 0 ? 1 : max(0.5, 0.82 - Double(fromEnd - 1) * 0.1)
    }

    private static let bottomID = "captions-bottom"
    static let meColor = Color(red: 0.55, green: 0.80, blue: 1.0)
    static let aiColor = Color(red: 0.80, green: 0.68, blue: 1.0)
    /// 开过麦克风才标「我 / 对方」
    private var showSpeakers: Bool { model.micOn || model.lines.contains { $0.speaker == .me } }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
    }
}

/// 说完的一句：换人时上面标一次是谁；原文小字、译文大字（译文晚一两秒出来）
private struct CaptionBlock: View {
    let speaker: CaptionsModel.Speaker
    let original: String
    let translated: String?
    let emphasis: Double
    let label: Bool
    var aiFixed = false

    private var tint: Color { speaker == .me ? CaptionsView.meColor : .white }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if label { SpeakerLabel(speaker: speaker) }
            Text(original)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.38 + 0.3 * emphasis))
            (Text(translated ?? "…").foregroundColor(tint.opacity(emphasis >= 1 ? 1 : emphasis))
             + Text(aiFixed ? "  ✦" : "").font(.system(size: 12)).foregroundColor(CaptionsView.aiColor.opacity(0.8)))
                .font(.system(size: emphasis >= 1 ? 22 : 19, weight: emphasis >= 1 ? .semibold : .medium))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 正在说的那句：原文大字、一个词一个词地出（像 YouTube 的 CC），末尾闪动光标；说完才翻译
private struct LiveCaption: View {
    let speaker: CaptionsModel.Speaker
    let text: String
    let label: Bool

    private var tint: Color { speaker == .me ? CaptionsView.meColor : .white }

    @State private var shown = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if label { SpeakerLabel(speaker: speaker) }
            // 光标接在最后一个字后面（折行时也跟着走），每 0.6 秒闪一下
            TimelineView(.periodic(from: .now, by: 0.6)) { ctx in
                let on = Int(ctx.date.timeIntervalSinceReferenceDate / 0.6) % 2 == 0
                (Text(shown).foregroundColor(tint.opacity(0.95))
                 + Text(" ▍").foregroundColor(tint.opacity(on ? 0.7 : 0.15)))
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(2).truncationMode(.head)
            }
        }
        // 新识别出的字像打字一样一个个出来；识别改了前面的字，从改的地方重打
        .task(id: text) {
            let target = Array(text)
            var n = Typewriter.start(shown: shown, target: text)
            shown = String(target.prefix(n))
            while n < target.count {
                try? await Task.sleep(for: .milliseconds(Typewriter.tickMilliseconds))
                if Task.isCancelled { return }
                n = min(target.count, n + Typewriter.step(remaining: target.count - n))
                shown = String(target.prefix(n))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 换人说话时的小标题：圆点 + 我 / 对方
private struct SpeakerLabel: View {
    let speaker: CaptionsModel.Speaker
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(speaker == .me ? CaptionsView.meColor : Color.white.opacity(0.55)).frame(width: 6, height: 6)
            Text(speaker == .me ? "我" : "对方")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(speaker == .me ? CaptionsView.meColor : .white.opacity(0.6))
        }
        .padding(.bottom, 1)
    }
}

/// 右下角的拖动角标：鼠标停在字幕条上时出现，提示可以拖边缘调大小
private struct ResizeGrip: View {
    var body: some View {
        Canvas { ctx, size in
            for i in 0..<3 {
                let o = CGFloat(i) * 3
                var path = Path()
                path.move(to: CGPoint(x: size.width - 2, y: o + 2))
                path.addLine(to: CGPoint(x: o + 2, y: size.height - 2))
                ctx.stroke(path, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            }
        }
        .frame(width: 12, height: 12)
        .help(String(localized: "拖边缘可以调大小"))
    }
}

/// 打字效果：从已经显示的地方往后补；一次来很多字就每步多打几个，0.3 秒内打完
enum Typewriter {
    static let tickMilliseconds = 20

    /// 从新旧文字相同的部分之后开始打
    static func start(shown: String, target: String) -> Int {
        zip(shown, target).prefix { $0 == $1 }.count
    }

    static func step(remaining: Int) -> Int { max(1, remaining / 15) }
}
