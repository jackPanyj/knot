import AppKit
import SwiftUI
import Combine
import ScreenCaptureKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings.shared
    let hotkeys = HotkeyManager()
    private var menuBar: MenuBarController?
    private var menuBarHider: MenuBarHider?
    /// 脚本注册的快捷键单独一个 manager：重载脚本时只注销它们
    private let scriptHotkeys = HotkeyManager()
    private var script: ScriptEngine?
    private var scriptWatcher: ScriptWatcher?
    private let hyperKey = HyperKeyController()
    private let modifierWatcher = ModifierWatcher()
    private let pasteboardWatcher = PasteboardChangeWatcher()
    private let keepAwake = KeepAwake()
    private var lockedRestart: LockedRestart?
    private var convertService: ConvertService?
    private lazy var captions = MeetingCaptions(settings: settings)
    /// 已知会抢同一快捷键、且正在运行的 App
    private(set) var hotkeyConflicts: [HotkeyAction: String] = [:]
    private var pinnedWidgets: PinnedWidgets?
    private var clipboardStore: ClipboardStore?
    private var clipboardMonitor: ClipboardMonitor?
    private var clipboardPanel: ClipboardPanelController?
    private lazy var translationPanel = TranslationPanelController(settings: settings)
    private var launcher: LauncherController<AnyView, AnyView>?
    private var widgetStore: WidgetDataStore?
    private let settingsStatus = SettingsStatus()
    private lazy var settingsWindow = SettingsWindowController(settings: settings, status: settingsStatus) { [weak self] in
        try? self?.clipboardStore?.clearAll()
    }
    private var observers: Set<AnyCancellable> = []
    private let recorder = ScreenRecorder()
    private var recordTimer: Timer?
    private var recordBorder: RecordingBorderWindow?

    /// 各功能入口，后续任务逐个接上
    private(set) lazy var handlers: [HotkeyAction: () -> Void] = [
        .capture: {},
        .record: {},
        .selectionTranslate: {},
        .captureTranslate: {},
        .inputTranslate: {},
        .clipboard: {},
        .launcher: {},
    ]

    /// 跑单元测试时 App 只是测试宿主，不注册快捷键、不登记开机自启、不监听剪贴板
    static var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = AppLanguage.atLaunch   // 先记下启动时的语言，之后在设置里改了才知道要不要重启
        NSApp.mainMenu = MainMenu.make()
        guard !Self.isRunningTests else { return }
        knotLog("launch \(UpdateChecker.currentVersion) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        PinWindow.saveDirectory = { [settings] in settings.saveDirectory }
        // 访达右键「服务 → 用 Knot 转换格式」
        convertService = ConvertService { ConvertPanel.shared.show(files: $0) }
        NSApp.servicesProvider = convertService
        NSUpdateDynamicServices()
        var actions = MenuActions()
        actions.capture = { [weak self] in self?.handlers[.capture]?() }
        actions.record = { [weak self] in self?.handlers[.record]?() }
        actions.captureTranslate = { [weak self] in self?.handlers[.captureTranslate]?() }
        actions.inputTranslate = { [weak self] in self?.handlers[.inputTranslate]?() }
        actions.clipboard = { [weak self] in self?.handlers[.clipboard]?() }
        actions.launcher = { [weak self] in self?.handlers[.launcher]?() }
        actions.toggleClipboardPause = { [weak self] in
            guard let self else { return }
            self.settings.clipboardPaused.toggle()
            self.menuBar?.setClipboardPaused(self.settings.clipboardPaused)
        }
        actions.settings = { [weak self] in self?.settingsWindow.show() }
        actions.hotkeySettings = { [weak self] in self?.settingsWindow.show(page: .hotkeys) }
        actions.whatsNew = { [weak self] in
            WhatsNewWindow.show()
            self?.settings.lastSeenVersion = UpdateChecker.currentVersion
            self?.menuBar?.setWhatsNew(false)
        }
        actions.checkUpdates = { Task { await UpdateManager.shared?.check(manual: true) } }
        actions.feedback = { FeedbackController.show() }
        actions.keepAwake = { [weak self] d in
            MemoryWatch.shared.note("keepAwake")
            self?.keepAwake.start(for: d)
        }
        CaptureSession.afterFreeze = { [weak self] in self?.menuBar?.closeMenu() }
        actions.toggleCaptions = { [weak self] in
            MemoryWatch.shared.note("captions")
            self?.captions.toggle()
        }
        actions.stopKeepAwake = { [weak self] in self?.keepAwake.stop() }
        actions.pomodoroToggle = { PomodoroNotifier.prepare(); Pomodoro.shared.toggle() }
        actions.pomodoroSkip = { Pomodoro.shared.skip() }
        actions.pomodoroStop = { Pomodoro.shared.stop() }
        actions.toggleMenuBarItems = { [weak self] all in
            MemoryWatch.shared.note(HotkeyAction.toggleMenuBarItems.rawValue)
            self?.menuBarHider?.toggle(includingAlwaysHidden: all)
        }
        let usedBefore = settings.hasUsedBefore
        FeedbackController.checkCrashOnLaunch(settings: settings)
        MemoryWatch.shared.start()
        TokenUsageSchedule.start()
        let updates = UpdateManager(settings: settings)
        UpdateManager.shared = updates
        updates.start()
        FloatingPanel.openSettings = { [weak self] in self?.settingsWindow.show() }
        // Knot 图标的位置要在创建前定好（第一次打开收起菜单栏图标时会挪到分隔符右边）
        if settings.menuBarHiding { prepareMenuBarLayout() }
        menuBar = MenuBarController(actions: actions)
        menuBar?.setClipboardPaused(settings.clipboardPaused)
        setUpMenuBarHider()
        let current = UpdateChecker.currentVersion
        let lastSeen = WhatsNew.initialLastSeen(stored: settings.lastSeenVersion, existingUser: usedBefore, current: current)
        if WhatsNew.shouldShow(lastSeen: lastSeen, current: current), !Changelog.groups(for: current, in: Changelog.bundled).isEmpty {
            menuBar?.setWhatsNew(true)
            knotLog("whats new pending: \(lastSeen) → \(current)")
        } else if settings.lastSeenVersion == nil || UpdateChecker.isNewer(current, than: lastSeen) {
            settings.lastSeenVersion = current
        }
        setUpClipboard()
        setUpTranslation()
        setUpCapture()
        setUpLauncher()
        setUpScript()
        // 关着时也清一次：上次 Knot 崩溃没来得及还原的话，Caps Lock 还被改成 F18
        if settings.capsLockHyper { hyperKey.setEnabled(true) } else { HyperKey.applyMapping(false) }
        settings.$capsLockHyper.dropFirst().sink { [weak self] on in
            guard let self else { return }
            if on && !Permissions.accessibility { Permissions.request(.accessibility) }
            DispatchQueue.main.async { self.hyperKey.setEnabled(on) }
        }.store(in: &observers)
        registerHotkeys()
        applyLaunchAtLogin(settings.launchAtLogin)
        settings.$hotkeys.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.registerHotkeys() }
        }.store(in: &observers)

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshHotkeyConflicts() }
            }.store(in: &observers)
        }
        settings.$launchAtLogin.dropFirst().sink { [weak self] on in self?.applyLaunchAtLogin(on) }.store(in: &observers)
        settings.$clipboardPaused.dropFirst().sink { [weak self] paused in self?.menuBar?.setClipboardPaused(paused) }.store(in: &observers)
        keepAwake.resumeAfterRestart()
        setUpLockedRestart()
        open(urlInbox.open())
    }

    /// 锁屏后内存偏高就悄悄重启一次
    private func setUpLockedRestart() {
        let launched = Date()
        let r = LockedRestart(environment: .init(
            memoryMB: { MemoryStats.current().now },
            uptime: { Date().timeIntervalSince(launched) },
            isLocked: { ScreenLock.isLocked },
            busy: { [weak self] in self?.busyReason },
            restart: { [weak self] in
                guard let self else { return }
                self.keepAwake.saveForRestart()
                AppRelaunch.run(background: true, keepAwake: self.keepAwake.isActive)
            }))
        r.start()
        lockedRestart = r
    }

    /// 正在做的事，重启会打断或丢掉东西（保持唤醒不算：重启后会接着保持）
    private var busyReason: String? {
        if recorder.isRecording || savingRecording || startingRecording { return "recording" }
        if captions.isRunning { return "captions" }
        if Pomodoro.shared.state != .idle { return "pomodoro" }
        if CaptureSession.current != nil || ScrollCaptureController.current != nil { return "capture" }
        if PinWindow.openCount > 0 { return "pinned image" }
        if ConvertPanel.shared.model.running { return "convert" }
        if UpdateManager.shared?.downloading == true { return "update download" }
        return LockedRestart.blockingWindow(in: NSApp.windows).map { "window \($0.className)" }
    }

    /// 第一次打开收起菜单栏图标：用过 Ice 的照搬它的布局和收回设置。返回 true = Knot 图标要挪位置
    @discardableResult
    private func prepareMenuBarLayout() -> Bool {
        let d = UserDefaults.standard
        let ice = UserDefaults(suiteName: MenuBarLayout.iceBundleID)
        if d.object(forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue)) == nil, let ice, let imported = MenuBarLayout.iceSettings(ice) {
            settings.menuBarAlwaysHidden = imported.alwaysHidden
            settings.menuBarRehide = imported.rehide
            settings.menuBarRehideSeconds = imported.seconds
            knotLog("menu bar layout imported from Ice")
        }
        return MenuBarLayout.seed(d, ice: ice)
    }

    private func setUpMenuBarHider() {
        let hider = MenuBarHider(settings: settings)
        hider.knotFrame = { [weak self] in self?.menuBar?.iconFrame }
        hider.onChange = { [weak self] sections in
            guard let self else { return }
            self.menuBar?.setHiderState(enabled: self.settings.menuBarHiding, shown: sections.anyShown, alwaysHidden: self.settings.menuBarAlwaysHidden)
        }
        // 打开开关时先定位置（同步），分隔符随后在 hider 里异步加上
        settings.$menuBarHiding.dropFirst().filter { $0 }.sink { [weak self] _ in
            guard let self, self.prepareMenuBarLayout() else { return }
            self.menuBar?.rebuildStatusItem()
        }.store(in: &observers)
        hider.start()
        menuBarHider = hider
        captions.onChange = { [weak self] in
            guard let self else { return }
            self.menuBar?.setCaptions(active: self.captions.isRunning)
        }
        keepAwake.onChange = { [weak self] in
            guard let self else { return }
            self.menuBar?.setKeepAwake(active: self.keepAwake.isActive, endsAt: self.keepAwake.endsAt)
        }
        let pomodoro = Pomodoro.shared
        pomodoro.onChange = { [weak self] in
            self?.menuBar?.setPomodoro(menuTitle: pomodoro.menuTitle(), status: pomodoro.status(), state: pomodoro.state)
        }
        pomodoro.onPhaseEnd = { ended in
            let msg = pomodoro.endMessage(ended)
            PomodoroNotifier.notify(title: msg.title, body: msg.body)
            knotLog("pomodoro \(ended.rawValue) ended")
        }
        setHandler(.toggleMenuBarItems) { [weak self] in
            guard let self else { return }
            if self.settings.menuBarHiding { self.menuBarHider?.toggle(includingAlwaysHidden: false) } else { self.settingsWindow.show(page: .menuBar) }
        }
    }

    private func setUpScript() {
        var actions = ScriptActions()
        actions.openApp = { app, placement in
            MemoryWatch.shared.note("script:openApp")
            return AppOpener.open(app, placement: placement)
        }
        actions.moveWindow = { WindowMover.moveFrontmost($0) }
        actions.alert = { ScriptAlert.show($0) }
        actions.log = { knotLog("script: \($0)") }
        actions.startModifierWatch = { [modifierWatcher] in modifierWatcher.start($0) }
        actions.stopModifierWatch = { [modifierWatcher] in modifierWatcher.stop() }
        actions.startClipboardWatch = { [pasteboardWatcher] in pasteboardWatcher.start($0) }
        actions.stopClipboardWatch = { [pasteboardWatcher] in pasteboardWatcher.stop() }
        actions.keystroke = { combo in
            guard Permissions.accessibility else { return false }
            Paster.send(combo)
            return true
        }
        actions.frontApp = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
        let engine = ScriptEngine(actions: actions,
                                  register: { [scriptHotkeys] combo, label, handler in scriptHotkeys.register(combo, label: label, handler: handler) },
                                  unregisterAll: { [scriptHotkeys] in scriptHotkeys.unregisterAll() },
                                  reserved: { [settings] in
                                      Dictionary(settings.hotkeys.map { ($0.value, $0.key.title) }, uniquingKeysWith: { a, _ in a })
                                  })
        script = engine
        settingsStatus.script = engine
        settingsStatus.reloadScript = { [weak engine] in engine?.loadFile(at: ScriptEngine.defaultURL) }
        let watcher = ScriptWatcher(url: ScriptEngine.defaultURL) { [weak engine] in
            knotLog("script changed, reloading")
            engine?.loadFile(at: ScriptEngine.defaultURL)
        }
        watcher.start()
        scriptWatcher = watcher
    }

    /// 正在录屏时退出：先把录像收尾存好再退，不然文件打不开
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard recorder.isRecording || savingRecording else { return .terminateNow }
        knotLog("quit while recording: saving first")
        quitAfterSaving = true
        if recorder.isRecording { stopRecording() }
        // 万一收尾卡住，也不能一直退不掉
        let t = Timer(timeInterval: 15, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finishQuitting() } }
        RunLoop.main.add(t, forMode: .common)
        return .terminateLater
    }

    private func finishQuitting() {
        guard quitAfterSaving else { return }
        quitAfterSaving = false
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    /// 退出时把 Caps Lock 还原（hidutil 的映射不随 Knot 退出消失）
    func applicationWillTerminate(_ notification: Notification) {
        if hyperKey.isActive { hyperKey.setEnabled(false) }
    }

    /// 按当前设置重新注册全部快捷键；有失败就在菜单栏图标上提示
    func registerHotkeys() {
        hotkeys.unregisterAll()
        for action in HotkeyAction.allCases {
            guard let combo = settings.hotkeys[action] else { continue }
            hotkeys.register(combo, for: action) { [weak self] in self?.handlers[action]?() }
        }
        refreshHotkeyConflicts()
        // Knot 自己的快捷键先注册，脚本再跟着重载（避开和 Knot 撞的组合）
        script?.loadFile(at: ScriptEngine.defaultURL)
    }

    /// 按当前运行的 App 重新算快捷键冲突，更新菜单栏提示和设置页
    func refreshHotkeyConflicts() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        hotkeyConflicts = HotkeyConflicts.conflicts(hotkeys: settings.hotkeys, runningBundleIDs: running, system: SystemShortcuts.current())
        menuBar?.setWarning(!hotkeys.failed.isEmpty || !hotkeyConflicts.isEmpty)
        let menuOrder: [HotkeyAction] = [.capture, .record, .captureTranslate, .inputTranslate, .clipboard, .launcher]
        var hints: [Int: String] = [:]
        for (index, action) in menuOrder.enumerated() {
            let text = settings.hotkeys[action]?.display ?? ""
            if let owner = hotkeyConflicts[action] {
                hints[index] = String(localized: "\(text)（与 \(owner) 冲突）")
            } else {
                hints[index] = hotkeys.failed.contains(action) ? String(localized: "\(text)（被占用）") : text
            }
        }
        menuBar?.setShortcutHints(hints)
        settingsStatus.failedHotkeys = hotkeys.failed
        settingsStatus.hotkeyConflicts = hotkeyConflicts
    }

    /// 开机自启：登记的是当前这个 .app 的位置
    private func applyLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        let here = Bundle.main.bundlePath
        let key = "launchAtLoginPath"
        do {
            if on {
                // App 换了位置（比如改名 Knot → Knot）：旧登记指向旧路径，重新登记一次
                if service.status == .enabled, UserDefaults.standard.string(forKey: key) != here { try? service.unregister() }
                if service.status != .enabled { try service.register() }
                UserDefaults.standard.set(here, forKey: key)
            }
            if !on, service.status == .enabled { try service.unregister() }
        } catch {
            knotLog("launch at login failed: \(error)", level: "error")
        }
    }

    private func setUpClipboard() {
        do {
            let store = try ClipboardStore(directory: AppPaths.clipboard)
            clipboardStore = store
            let monitor = ClipboardMonitor(store: store, settings: settings)
            monitor.start()
            clipboardMonitor = monitor
            let panel = ClipboardPanelController(store: store)
            clipboardPanel = panel
            setHandler(.clipboard) { panel.toggle() }
        } catch {
            knotLog("clipboard store failed: \(error)", level: "error")
        }
    }

    private func setUpTranslation() {
        setHandler(.selectionTranslate) { [weak self] in
            Task { @MainActor in
                let text = await SelectionGrabber.grab()
                self?.translationPanel.show(text: text, near: NSEvent.mouseLocation)
            }
        }
        setHandler(.inputTranslate) { [weak self] in self?.translationPanel.show(text: nil, near: nil) }
    }

    private func setUpCapture() {
        setHandler(.capture) { [weak self] in
            guard let self else { return }
            CaptureSession.start(mode: .annotate, settings: self.settings) { [weak self] result in
                guard let self, let result else { return }
                self.handle(result)
            }
        }
        setHandler(.record) { [weak self] in self?.toggleRecording() }
        // 取色：会话自己复制色值，不用处理结果
        setHandler(.pickColor) { [settings] in CaptureSession.start(mode: .color, settings: settings) { _ in } }
        recorder.onInterrupted = { [weak self] error in
            guard let self, self.recorder.isRecording else { return }
            knotLog("recording interrupted: \(error.map { "\($0)" } ?? "unknown")", level: "error")
            self.stopRecording()
            // 在系统菜单栏里点「停止共享」是用户自己停的，不用提示
            if (error as? SCStreamError)?.code != .userStopped { ScriptAlert.show(String(localized: "录屏中断了，已录的部分会保存下来")) }
        }
        // 剪贴板贴到屏幕（像 Snipaste 的 F3）；剪贴板里没有能贴的就响一声
        setHandler(.pinClipboard) { if !ClipboardPin.pinCurrentPasteboard() { NSSound.beep() } }
        setHandler(.togglePins) { PinWindow.toggleAll() }
        menuBar?.onStopRecording = { [weak self] in self?.stopRecording() }
        setHandler(.captureTranslate) { [weak self] in
            guard let self else { return }
            CaptureSession.start(mode: .translate, settings: self.settings) { [weak self] result in
                guard let self, var result else { return }
                result.action = .translate
                self.handle(result)
            }
        }
        OCRResultPanel.shared.onTranslate = { [weak self] text in self?.translationPanel.show(text: text, near: NSEvent.mouseLocation) }
        OCRResultPanel.shared.onAddOTP = { text in
            let accounts = OTPImport.parse(text)
            let added = TwoFactorStore.shared.add(accounts)
            ScriptAlert.show(accounts.isEmpty ? String(localized: "这个二维码里没有能用的两步验证账号")
                             : added > 0 ? String(localized: "已添加 \(added) 个两步验证账号")
                             : TwoFactorStore.shared.lastAddFailed ? String(localized: "没能写进钥匙串，请再试一次") : String(localized: "这个账号已经添加过了"))
        }
    }

    // MARK: 录屏

    /// 录制时的控制条
    private var recordBar: RecordingControlBar?
    /// 摄像头小窗（设置里打开才有）
    private var recordWebcam: WebcamBubble?
    /// 从选好区域到真的开始录之间（倒计时、等系统开流）：这段时间再按快捷键不能又开一路
    private var startingRecording = false
    /// 正在给刚停下的录像收尾
    private var savingRecording = false
    private var quitAfterSaving = false
    /// 上一次录的区域（重录用）
    private var lastRecording: CaptureResult?
    /// 录屏前的倒计时（进行中才有）
    private var countdown: RecordingCountdown?

    private func toggleRecording() {
        // 倒计时中再按一次 ⌃⌘R：取消这次录屏
        if let countdown { countdown.cancel(); return }
        if recorder.isRecording { stopRecording(); return }
        if startingRecording { return }
        CaptureSession.start(mode: .record, settings: settings) { [weak self] result in
            guard let self, let result else { return }
            self.startRecording(result)
        }
    }

    private func startRecording(_ r: CaptureResult) {
        guard !startingRecording, !recorder.isRecording, !quitAfterSaving else { return }
        startingRecording = true
        lastRecording = r
        let scale = RecordGeometry.outputScale(screen: r.screen.scale, downscale: settings.recordDownscale)
        let region = RecordTarget.region(displayID: r.screen.displayID, selection: r.selection, screenFrame: r.screen.frame, scale: scale)
        let target: RecordTarget = r.windowID.map { .window($0, scale: scale) } ?? region
        // 录区域时画红框（整块屏、单个窗口不画）；红框本身不录进去
        let border = (r.windowID == nil && r.selection != r.screen.frame) ? RecordingBorderWindow(around: r.selection) : nil
        border?.orderFrontRegardless()
        try? FileManager.default.createDirectory(at: settings.saveDirectory, withIntermediateDirectories: true)
        Task {
            defer { startingRecording = false }
            // 先倒计时（倒计时窗关掉后才开录，不会录进去）
            if settings.recordCountdown > 0 {
                let cd = RecordingCountdown(seconds: settings.recordCountdown)
                let window = CountdownWindow(centeredIn: r.selection)
                window.onSkip = { [weak cd] in cd?.skip() }
                window.onCancel = { [weak cd] in cd?.cancel() }
                window.orderFrontRegardless()
                window.makeKey()
                countdown = cd
                let outcome = await cd.run { [total = settings.recordCountdown] n in window.show(n, of: total) }
                countdown = nil
                window.close()
                if outcome == .cancelled { border?.close(); return }
            }
            let url = settings.saveDirectory.appendingPathComponent(ScreenRecorder.fileName(for: Date()))
            // 录制区域旁边的控制条，和压暗层一样排除在画面外
            let bar = RecordingControlBar(selection: r.selection,
                                          onStop: { [weak self] in self?.stopRecording() },
                                          onDiscard: { [weak self] in self?.stopRecording(keep: false) },
                                          onTogglePause: { [weak self] in self?.togglePause() },
                                          onRestart: { [weak self] in self?.restartRecording() })
            bar.orderFrontRegardless()
            // 摄像头小窗要录进去，所以不排除；录单个窗口时录不到它，就不放
            if settings.recordWebcam, r.windowID == nil { recordWebcam = await WebcamBubble.show(in: r.selection) }
            do {
                let excluding = ([border, bar] as [NSWindow?]).compactMap { $0.map { CGWindowID($0.windowNumber) } }
                do {
                    try await recorder.start(target, to: url, systemAudio: settings.recordSystemAudio, microphone: settings.recordMicrophone,
                                             showClicks: settings.recordShowClicks, excluding: excluding)
                } catch {
                    guard let next = RecordTarget.fallback(after: error, from: target, region: region) else { throw error }
                    knotLog("recording: picked window is gone, recording its area instead", level: "warn")
                    try await recorder.start(next, to: url, systemAudio: settings.recordSystemAudio, microphone: settings.recordMicrophone,
                                             showClicks: settings.recordShowClicks, excluding: excluding)
                }
                knotLog("recording started: window=\(r.windowID != nil), size=\(Int(r.selection.width))x\(Int(r.selection.height)), systemAudio=\(settings.recordSystemAudio), mic=\(settings.recordMicrophone)")
                recordBorder = border
                recordBar = bar
                menuBar?.setRecording(ScreenRecorder.elapsedText(0))
                recordTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateRecordingTime() }
                }
            } catch {
                let ns = error as NSError
                knotLog("recording start failed: \(ns.domain) \(ns.code) \(ns.localizedDescription)", level: "error")
                border?.close()
                bar.close()
                recordWebcam?.close()
                recordWebcam = nil
                let alert = NSAlert()
                alert.messageText = String(localized: "录屏没开始")
                alert.informativeText = error is CaptureError
                    ? String(localized: "没找到要录的窗口或屏幕，换个区域再试一次。")
                    : String(localized: "\(error.localizedDescription)\n\n需要在 系统设置 → 隐私与安全性 → 屏幕与系统录音 里允许 Knot。")
                NSApp.activate()
                startingRecording = false
                await ModalAlert.show(alert)
            }
        }
    }

    private func updateRecordingTime() {
        let text = ScreenRecorder.elapsedText(recorder.elapsedSeconds)
        menuBar?.setRecording(recorder.isPaused ? "⏸ " + text : text)
        recordBar?.model.elapsed = text
        recordBar?.model.paused = recorder.isPaused
    }

    private func togglePause() {
        if recorder.isPaused { recorder.resume() } else { recorder.pause() }
        updateRecordingTime()
    }

    /// 重录：丢掉这段，同一块区域重新倒计时开录
    private func restartRecording() {
        guard let r = lastRecording else { return }
        stopRecording(keep: false) { [weak self] in self?.startRecording(r) }
    }

    /// keep = false：丢弃（停掉并删掉文件，不弹预览）
    private func stopRecording(keep: Bool = true, then: (() -> Void)? = nil) {
        guard recorder.isRecording else { return }
        recordWebcam?.close()
        recordWebcam = nil
        recordTimer?.invalidate()
        recordTimer = nil
        menuBar?.setRecording(nil)
        recordBorder?.close()
        recordBorder = nil
        recordBar?.close()
        recordBar = nil
        savingRecording = true
        Task {
            let saved = await recorder.stop()
            savingRecording = false
            defer { finishQuitting() }
            guard let url = saved else {
                knotLog("recording stop failed", level: "error")
                if keep { ScriptAlert.show(String(localized: "录屏没保存成功")) }
                then?()
                return
            }
            if !keep {
                try? FileManager.default.removeItem(at: url)
                knotLog("recording discarded", level: "error")
                then?()
                return
            }
            knotLog("recording saved \(url.lastPathComponent)", level: "error")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
            RecordingToast.shared.show(url)
        }
    }

    private func handle(_ result: CaptureResult) {
        MemoryWatch.shared.note("capture:\(result.action)")
        let scale = result.screen.scale
        let style = CaptureStyle(shadow: settings.captureRegionShadow, corner: settings.captureCorner, background: settings.captureBackground)
        switch result.action {
        case .copy:
            CaptureExporter.copy(ImageStyler.output(result.image, scale: scale, isWindow: result.windowID != nil,
                                                            windowShadow: settings.captureWindowShadow, style: style), scale: scale)
        case .save:
            let image = ImageStyler.output(result.image, scale: scale, isWindow: result.windowID != nil,
                                           windowShadow: settings.captureWindowShadow, style: style)
            do {
                _ = try CaptureExporter.save(image, to: settings.saveDirectory, at: Date(), scale: scale)
            } catch {
                knotLog("save failed: \(error)", level: "error")
                CaptureExporter.copy(image, scale: scale)
            }
        case .scroll:
            ScrollCaptureController.start(selection: result.selection, screen: result.screen) { [weak self] image in
                guard let self, let image else { return }
                let styled = ImageStyler.output(image, scale: scale, isWindow: false, style: style)
                CaptureExporter.copy(styled, scale: scale)
                LongShotWindow.show(image, scale: scale, settings: self.settings)
            }
        case .beautify:
            BeautifyWindow.show(result.image, scale: scale, settings: settings)
        case .pin:
            PinWindow.pin(result.image, scale: scale, at: result.selection)
        case .ocr, .translate:
            let image = result.image
            let action = result.action
            let anchor = CGPoint(x: result.selection.minX, y: result.selection.minY)
            Task { @MainActor in
                let text = (try? await TextRecognizer.recognize(image)) ?? ""
                if action == .translate, LanguageRouter.isTranslatable(text) {
                    self.translationPanel.show(text: text, near: anchor)
                } else {
                    // 只从文字里找链接（给「打开」「复制」）；二维码留给「扫二维码」：检测二维码要加载系统模型，瞬间多占约 70 MB
                    OCRResultPanel.shared.show(text, findings: CodeFinder.findings(text: text, codes: []))
                }
            }
        case .scanQR:
            let codes = CodeFinder.codes(in: result.image)
            if codes.isEmpty {
                ScriptAlert.show(String(localized: "没找到二维码"))
            } else {
                OCRResultPanel.shared.show(CodeFinder.visibleText(codes: codes), findings: CodeFinder.findings(text: "", codes: codes),
                                           title: String(localized: "扫码结果"))
            }
        }
    }

    private func setUpLauncher() {
        // 第一次启动：建插件文件夹，放一份插件写法说明
        do { try PluginInstaller.installDefaultsIfNeeded() } catch { knotLog("install plugin readme failed: \(error)", level: "error") }
        let store = WidgetDataStore(cacheURL: WidgetDataStore.defaultCacheURL)
        store.autoAddAIQuota = AIQuota.toolsInstalled
        store.settings = settings
        settingsWindow.widgetStore = store
        store.refreshPlugins()   // 启动时先取一次，第一次打开启动器就有数
        var openRoute: (LauncherRoute) -> Void = { _ in }
        var closeLauncher: () -> Void = {}
        var pinned: PinnedWidgets?
        let launcher = LauncherController<AnyView, AnyView>(
            home: { AnyView(WidgetHome(store: store, open: { openRoute($0) }, openSettings: { [weak self] in
                closeLauncher()
                self?.settingsWindow.show(page: .widgets)
            }, pin: { pinned?.pin($0) }, unpin: { pinned?.unpin($0) }, isPinned: { pinned?.isPinned($0) ?? false })) },
            detail: { route, selection in AnyView(WidgetDetailView(store: store, route: route, selection: selection)) })
        openRoute = { [weak launcher] in launcher?.open($0) }
        closeLauncher = { [weak launcher] in launcher?.close() }
        // 钉到桌面的卡：点一下打开启动器并进详情页
        // 钉住的卡启动时就要画，不能等第一次打开启动器才知道放大多少
        UIScale.factor = settings.launcherSize.scale
        pinned = PinnedWidgets(settings: settings, store: store, open: { [weak launcher] route in
            launcher?.show()
            launcher?.open(route)
        })
        pinnedWidgets = pinned
        launcher.model.otpSearch = { TwoFactorStore.shared.matches($0) }
        launcher.model.otpNameSearch = { TwoFactorStore.shared.nameMatches($0) }
        launcher.detailCount = { route in
            if case .plugin(let id, _) = route { return store.plugin(id)?.output?.detail?.items.count ?? 0 }
            return 0
        }
        launcher.onTranslate = { [weak self] text in self?.translationPanel.show(text: text, near: nil) }
        launcher.onToolCommand = { [weak self] id in
            guard let self else { return }
            MemoryWatch.shared.note("command:\(id)")
            if id == "settings" { self.settingsWindow.show(); return }
            if id == "twoFactor" { self.settingsWindow.show(page: .twoFactor); return }
            if id == ToolCommands.meetingCaptions.id {
                MemoryWatch.shared.note("captions")
                self.captions.toggle()
                return
            }
            if id == ToolCommands.convert.id {
                // 启动器不激活 Knot，访达还在最前面，能读到它选中的文件
                ConvertPanel.shared.show(files: FinderSelection.current())
                return
            }
            if id == ToolCommands.pomodoro.id {
                PomodoroNotifier.prepare()
                Pomodoro.shared.toggle()
                ScriptAlert.show(Pomodoro.shared.menuTitle())
                return
            }
            if id == ToolCommands.scanQR.id { self.startScanQR(); return }
            if id == ToolCommands.keepAwake.id {
                self.keepAwake.toggle()
                ScriptAlert.show(self.keepAwake.isActive ? String(localized: "保持唤醒：已打开") : String(localized: "保持唤醒：已关闭"))
                return
            }
            if let action = HotkeyAction(rawValue: id) { self.handlers[action]?() }
        }
        launcher.quickAI = { [settings] q, history in
            guard let ref = settings.quickAIModel, let p = settings.provider(ref.providerID), p.enabled else { return nil }
            return (ref.title(in: settings.aiProviders),
                    AIClient.stream(provider: p, model: ref.model, system: QuickAIState.systemPrompt(
                        instructions: settings.aiInstructions,
                        claudeMD: settings.aiIncludeClaudeMD ? try? String(contentsOf: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/CLAUDE.md"), encoding: .utf8) : nil),
                                    text: q, history: history))
        }
        launcher.commandHotkey = { [settings] id in
            id == "settings" ? "⌘," : HotkeyAction(rawValue: id).flatMap { settings.hotkeys[$0]?.display }
        }
        launcher.aiAvailable = { [settings] in
            guard let ref = settings.quickAIModel, let p = settings.provider(ref.providerID), p.enabled else { return false }
            return p.isUsable(apiKey: p.kind.needsKey ? Keychain.get(account: p.id.uuidString) : nil)
        }
        launcher.onShow = { store.appear() }
        launcher.onHide = { store.disappear() }
        widgetStore = store
        self.launcher = launcher
        settings.$launcherSize.sink { [weak launcher] in UIScale.factor = $0.scale; launcher?.size = $0 }.store(in: &observers)
        setHandler(.launcher) { launcher.toggle() }
    }

    /// 扫二维码：框选屏幕上的二维码（启动器命令、knot scan、knot://scan-qr）
    private func startScanQR() {
        CaptureSession.start(mode: .scan, settings: settings) { [weak self] result in
            guard let self, var result else { return }
            result.action = .scanQR
            self.handle(result)
        }
    }

    /// knot:// 网址（命令行 `knot capture` 等也走这里）
    func application(_ application: NSApplication, open urls: [URL]) { open(urlInbox.receive(urls)) }

    private var urlInbox = URLInbox()

    private func open(_ urls: [URL]) {
        for url in urls {
            guard let action = KnotURL.action(url) else { knotLog("url: unknown \(url.host ?? "")"); continue }
            knotLog("url: \(url.host ?? "")")
            switch action {
            // 网址（可能是网页里的链接）只能开始录，不能把正在录的停掉
            case .hotkey(.record) where recorder.isRecording || countdown != nil: knotLog("url: already recording")
            case .hotkey(let a): handlers[a]?()
            case .captions: captions.toggle()
            case .convert(let files): ConvertPanel.shared.show(files: files)
            case .scanQR: startScanQR()
            case .notify(let title, let body): KnotNotifier.post(title: title, body: body)
            }
        }
    }

    func setHandler(_ action: HotkeyAction, _ handler: @escaping () -> Void) {
        handlers[action] = {
            MemoryWatch.shared.note(action.rawValue)
            handler()
        }
    }
}
