import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import Translation

/// 双语字幕（原名会议字幕）：听电脑里播放的声音（会议软件里对方的声音），实时转文字，整句翻译（英译中或中译英）
@MainActor
final class MeetingCaptions {
    let model = CaptionsModel()
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        model.direction = settings.captionDirection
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
            ScriptAlert.show(String(localized: "双语字幕需要 macOS 26 或更新"))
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
                                       downloadPack: { [weak self] in self?.downloadLanguagePack() })
        panel = p
        model.isShown = true
        p.showAtBottom()
        onChange()
        startSession()
    }

    /// 字幕条上的「下载语言包」：弹系统的下载窗口，下好后把已经出来的句子补上翻译
    func downloadLanguagePack() {
        guard #available(macOS 15, *) else { return }   // 双语字幕本来就要 26，这里只为编译
        let d = model.direction
        LanguagePackWindow.present(source: d.source, target: d.target) { [weak self] in
            guard let self else { return }
            self.model.needsLanguagePack = false
            if #available(macOS 26, *), let s = self.session as? CaptionsSession { s.retranslateMissing() }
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

    /// 上一次因为中断自动重开的时间
    private var lastRestart: Date?

    /// 系统把声音采集停了（比如拔掉显示器）、或识别出错停了：自动重开一次；短时间里又断就告诉用户
    @available(macOS 26, *)
    private func interrupted(_ s: CaptionsSession) {
        guard session === s else { return }
        session = nil
        Task { await s.stop() }
        if let t = lastRestart, Date().timeIntervalSince(t) < 10 {
            model.status = String(localized: "字幕中断了，关掉再打开试试")
            return
        }
        lastRestart = Date()
        startSession()
    }

    private func startSession() {
        guard #available(macOS 26, *) else { return }
        model.status = String(localized: "正在准备…")
        knotLog("captions start \(model.direction.rawValue)")
        let s = CaptionsSession(model: model, direction: model.direction)
        session = s
        s.onInterrupted = { [weak self, weak s] in if let s { self?.interrupted(s) } }
        Task {
            do {
                try await s.start()
                guard self.session === s else { return }
                if self.model.lines.isEmpty, self.model.partial.isEmpty { self.model.status = String(localized: "正在听电脑里的声音…") }
            } catch {
                guard self.session === s else { return }   // 已经关了、或换了方向：旧的一路不用管
                await s.stop()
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
        model.isShown = false
        model.reset()
        onChange()
        knotLog("captions stop")
    }
}

/// 一次字幕：抓系统声音（对方、视频）→ 识别 → 翻译
@available(macOS 26, *)
@MainActor
private final class CaptionsSession {
    private let model: CaptionsModel
    private let direction: CaptionDirection
    private let translator = AppleTranslationEngine(forCaptions: true)
    private var transcribers: [CaptionsModel.Speaker: LiveTranscriber] = [:]
    private var tap: SystemAudioTap?
    /// 「正在准备」时就被关掉：后面的步骤不再继续，不然关掉以后才开始录系统声音
    private let gate = StartGate()
    var onInterrupted: () -> Void = {}

    init(model: CaptionsModel, direction: CaptionDirection) {
        self.model = model
        self.direction = direction
    }

    func start() async throws {
        startCutter()
        // 先看语言包：没装就马上给下载按钮，不用等第一句翻译失败
        if await LanguageAvailability().status(from: direction.source, to: direction.target) == .supported {
            model.needsLanguagePack = true
        }
        let lt = try await gate.step({ try await makeTranscriber(for: .them) }, undo: { await $0.cancel() })
        let tap = SystemAudioTap(onStop: { [weak self] in Task { @MainActor in self?.interrupted() } }) { [weak lt] buffer in lt?.append(buffer) }
        self.tap = tap
        try await gate.step({ try await tap.start() }, undo: { await tap.stop() })
    }

    private func interrupted() {
        if !gate.isStopped { onInterrupted() }
    }

    private func makeTranscriber(for speaker: CaptionsModel.Speaker) async throws -> LiveTranscriber {
        let d = speaker.direction(for: direction)
        let (t, format) = try await gate.step { try await LiveTranscriber.prepare(locale: d.speechLocale) }   // 第一次要下载模型，可能好几分钟
        let lt = LiveTranscriber(transcriber: t, format: format)
        transcribers[speaker] = lt
        lt.onError = { [weak self] in Task { @MainActor in self?.interrupted() } }
        try await lt.start { [weak self] text, isFinal in
            Task { @MainActor in self?.receive(text, isFinal: isFinal, speaker: speaker) }
        }
        return lt
    }

    private func receive(_ text: String, isFinal: Bool, speaker: CaptionsModel.Speaker) {
        guard model.direction == direction else { return }   // 已经换了方向，旧的一路晚到的结果不要
        let ids = model.apply(text, isFinal: isFinal, speaker: speaker)
        guard !ids.isEmpty, !model.needsLanguagePack else { return }   // 缺语言包：先只显示原文，下好再补
        translate(ids.compactMap { id in model.line(id).map { (id, $0.original, $0.speaker) } })
    }

    /// 语言包下好了：把还没翻译的句子补上
    func retranslateMissing() {
        translate(model.untranslated.map { ($0.id, $0.original, $0.speaker) })
    }

    private func translate(_ pieces: [(UUID, String, CaptionsModel.Speaker)]) {
        guard !pieces.isEmpty else { return }
        Task {
            do {
                // 一句一句翻，前一句先出来
                for (id, original, speaker) in pieces {
                    let d = speaker.direction(for: direction)
                    var last = ""
                    for try await p in translator.translate(original, from: d.source, to: d.target) { last = p }
                    guard model.direction == direction else { return }
                    model.setTranslation(id, last)
                }
            } catch {
                if case TranslationError.languagePackNotInstalled? = error as? TranslationError {
                    model.needsLanguagePack = true
                } else {
                    knotLog("captions translate failed: \(error.localizedDescription)", level: "warn")
                }
            }
        }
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
        gate.stop()
        cutter?.cancel()
        cutter = nil
        await tap?.stop()
        tap = nil
        for t in transcribers.values { await t.cancel() }
        transcribers = [:]
    }
}

/// 用录屏接口只抓系统声音（不含 Knot 自己的声音）；画面只要 2×2、1 帧/秒，几乎不占资源
@available(macOS 26, *)
private final class SystemAudioTap: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "knot.captions.audio")
    private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void

    private let onStop: @Sendable () -> Void

    init(onStop: @escaping @Sendable () -> Void, onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) {
        self.onStop = onStop
        self.onBuffer = onBuffer
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        knotLog("captions: system stopped the audio stream: \(error.localizedDescription)", level: "warn")
        onStop()
    }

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
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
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

    init(model: CaptionsModel, close: @escaping () -> Void, switchDirection: @escaping () -> Void, downloadPack: @escaping () -> Void = {}) {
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
        let host = NSHostingView(rootView: CaptionsView(model: model, close: close, switchDirection: switchDirection, downloadPack: downloadPack))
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
    var downloadPack: () -> Void = {}
    @State private var hover = false

    static let defaultSize = CGSize(width: 760, height: 300)
    static let minSize = CGSize(width: 420, height: 160)

    var body: some View {
        if model.isShown { bar }
    }

    private var bar: some View {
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
            PulsingDot(color: .systemRed).frame(width: 7, height: 7)
            Text("双语字幕").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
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
            if model.needsLanguagePack {
                Button(action: downloadPack) {
                    Label("缺翻译语言包，点这里下载", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(String(localized: "系统翻译要先下载这个方向的语言包（离线用，只下一次）。下好后已经出来的句子会自动补上翻译"))
            }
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
            .help(String(localized: "关闭双语字幕"))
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
            GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.lines.enumerated()), id: \.element.id) { i, line in
                            CaptionBlock(original: line.original, translated: line.translated, emphasis: emphasis(at: i),
                                         waiting: !model.needsLanguagePack)
                                .padding(.top, i == 0 ? 0 : 10)
                                .id(line.id)
                        }
                        if !model.partial.isEmpty {
                            LiveCaption(text: model.partial).padding(.top, model.lines.isEmpty ? 0 : 12)
                        }
                        // 最新一句下面留一段空：正在说的那句停在偏中间，不用一直盯着底边
                        Color.clear.frame(height: max(1, geo.size.height * Self.restBelowLatest)).id(Self.bottomID)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
                .onChange(of: model.lines) { scrollToBottom(proxy) }
                .onChange(of: model.partial) { scrollToBottom(proxy) }
                .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            }
        }
    }

    /// 越旧越淡：最新一句 1，往上依次变淡
    private func emphasis(at i: Int) -> Double {
        let fromEnd = model.lines.count - 1 - i + (model.hasAnyPartial ? 1 : 0)
        return fromEnd == 0 ? 1 : max(0.5, 0.82 - Double(fromEnd - 1) * 0.1)
    }

    private static let bottomID = "captions-bottom"
    /// 最新一句下面留出字幕区高度的多少
    static let restBelowLatest: CGFloat = 0.3

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
    }
}

/// 说完的一句：原文小字、译文大字（译文晚一两秒出来）
private struct CaptionBlock: View {
    let original: String
    let translated: String?
    let emphasis: Double
    /// 译文还在路上（显示「…」）；缺语言包时是 false：没有译文就只把原文当主字幕显示
    var waiting = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if translated == nil && !waiting {
                main(original)
            } else {
                Text(original)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.38 + 0.3 * emphasis))
                main(translated ?? "…")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func main(_ text: String) -> some View {
        Text(text)
            .font(.system(size: emphasis >= 1 ? 22 : 19, weight: emphasis >= 1 ? .semibold : .medium))
            .foregroundStyle(.white.opacity(emphasis >= 1 ? 1 : emphasis))
    }
}

/// 正在说的那句：原文大字、一个词一个词地出（像 YouTube 的 CC），末尾闪动光标；说完才翻译
private struct LiveCaption: View {
    let text: String
    private let tint = Color.white

    @State private var shown = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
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
