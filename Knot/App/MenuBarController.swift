import AppKit

/// 菜单栏里各项被点击时要做的事
struct MenuActions {
    var capture: () -> Void = {}
    var record: () -> Void = {}
    var captureTranslate: () -> Void = {}
    var inputTranslate: () -> Void = {}
    var clipboard: () -> Void = {}
    var launcher: () -> Void = {}
    var toggleClipboardPause: () -> Void = {}
    var settings: () -> Void = {}
    /// 菜单里「快捷键有冲突」那一行：打开快捷键设置
    var hotkeySettings: () -> Void = {}
    var checkUpdates: () -> Void = {}
    var feedback: () -> Void = {}
    var whatsNew: () -> Void = {}
    /// 显示 / 收起菜单栏图标；参数 = 连常隐藏区一起（菜单里按住 ⌥ 的那一项）
    var toggleMenuBarItems: (Bool) -> Void = { _ in }
    /// 保持唤醒：参数是时长（秒），nil = 一直
    var keepAwake: (TimeInterval?) -> Void = { _ in }
    var stopKeepAwake: () -> Void = {}
    /// 双语字幕开 / 关
    var toggleCaptions: () -> Void = {}
    /// 番茄钟：开始 / 暂停 / 继续、跳过、停止
    var pomodoroToggle: () -> Void = {}
    var pomodoroSkip: () -> Void = {}
    var pomodoroStop: () -> Void = {}
}

/// 菜单栏图标和菜单
@MainActor
final class MenuBarController: NSObject {
    nonisolated static let entryTitles = [String(localized: "截图"), String(localized: "录屏"), String(localized: "截图翻译"), String(localized: "输入翻译"), String(localized: "剪贴板历史"), String(localized: "启动器"), String(localized: "暂停记录剪贴板"), String(localized: "设置…"), String(localized: "检查更新…"), String(localized: "反馈问题…"), String(localized: "退出 Knot")]
    private static let pauseIndex = 6, settingsIndex = 7, updateIndex = 8, feedbackIndex = 9, quitIndex = 10

    private var statusItem: NSStatusItem
    private var menu: NSMenu?
    /// 录屏中：图标换成红点 + 计时，点一下停止
    var onStopRecording: (() -> Void)?
    private let actions: MenuActions
    private var items: [NSMenuItem] = []
    private var keepAwakeItem: NSMenuItem?
    private var keepAwakeState: (active: Bool, endsAt: Date?) = (false, nil)
    var keepAwakeTitleForTesting: String? { keepAwakeItem?.title }
    private var captionsItem: NSMenuItem?
    private var pomodoroItem: NSMenuItem?
    private var pomodoroState: Pomodoro.State = .idle
    /// 菜单栏图标旁边的番茄钟倒计时；nil = 不显示
    private var pomodoroStatus: Pomodoro.Status?
    private var recording = false
    var pomodoroTitleForTesting: String? { pomodoroItem?.title }
    var pomodoroItemTitlesForTesting: [String] { pomodoroItem?.submenu?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? [] }
    var statusTitleForTesting: String { statusItem.button?.title ?? "" }
    var statusIconIsTemplateForTesting: Bool { statusItem.button?.image?.isTemplate ?? false }
    var captionsItemForTesting: NSMenuItem? { captionsItem }
    private(set) var closeRequestsForTesting = 0
    var warningItemVisibleForTesting: Bool { warningItem.map { !$0.isHidden } ?? false }
    var iconIsLogoForTesting: Bool { statusItem.button?.image?.name() == "MenuBarIcon" }
    private var warningItem: NSMenuItem?
    private var warningSeparator: NSMenuItem?
    private var warning = false
    /// 有没看过的更新：图标右上角小红点，「更新内容…」后面也带红点
    private var whatsNewPending = false
    private var whatsNewItem: NSMenuItem?
    var whatsNewItemTitle: String { whatsNewItem?.title ?? "" }
    /// 菜单最上面的「显示隐藏的图标」（开了收起菜单栏图标才出现）
    private var hiderItems: [NSMenuItem] = []
    var hiderItemTitle: String { hiderItems.first?.title ?? "" }
    var hiderItemsHidden: Bool { hiderItems.allSatisfy(\.isHidden) }

    /// 测试里不起名：测试宿主就是 Knot.app，用真名会让系统改动用户真实的位置记录
    private let autosaveName: String?

    init(actions: MenuActions, defaults: UserDefaults = .standard,
         autosaveName: String? = AppDelegate.isRunningTests ? nil : MenuBarLayout.knotName) {
        self.actions = actions
        self.autosaveName = autosaveName
        if autosaveName != nil { MenuBarLayout.migrateKnotName(defaults) }
        statusItem = Self.makeStatusItem(autosaveName)
        super.init()
        buildMenu()
        updateIcon()
    }

    private static func makeStatusItem(_ autosaveName: String?) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // 起个固定名字，系统按它记位置（收起菜单栏图标要知道 Knot 图标在哪）
        if let autosaveName { item.autosaveName = autosaveName }
        return item
    }

    /// Knot 图标窗口在屏幕上的位置（全局坐标）
    var iconFrame: CGRect? { statusItem.button?.window?.frame }

    /// 改了 Knot 图标的位置记录后重建一次，才会挪到新位置
    func rebuildStatusItem(defaults: UserDefaults = .standard) {
        guard let autosaveName else { return }
        MenuBarLayout.preservingPosition(of: autosaveName, in: defaults) { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = Self.makeStatusItem(autosaveName)
        statusItem.menu = menu
        updateIcon()
    }

    /// enabled：开没开收起菜单栏图标；shown：现在是不是放出来了
    func setHiderState(enabled: Bool, shown: Bool, alwaysHidden: Bool) {
        guard hiderItems.count == 3 else { return }
        hiderItems[0].title = shown ? String(localized: "收起菜单栏图标") : String(localized: "显示隐藏的图标")
        hiderItems[0].isHidden = !enabled
        // 按住 ⌥ 时换成这一项（菜单的 alternate）
        hiderItems[1].title = shown ? String(localized: "收起菜单栏图标") : String(localized: "显示全部隐藏的图标（含常隐藏）")
        hiderItems[1].isHidden = !(enabled && alwaysHidden)
        hiderItems[2].isHidden = !enabled
    }

    /// 在菜单项后面显示快捷键文字，例如 "⌃⌘A"
    func setShortcutHints(_ hints: [Int: String]) {
        for (index, hint) in hints where index < items.count {
            items[index].title = Self.entryTitles[index] + (hint.isEmpty ? "" : "    " + hint)
        }
    }

    /// 快捷键注册失败或和别的 App 撞了：logo 不变，只在菜单最上面多一行提示
    func setWarning(_ on: Bool) {
        warning = on
        warningItem?.isHidden = !on
        warningSeparator?.isHidden = !on
        updateIcon()
    }

    func setWhatsNew(_ pending: Bool) {
        whatsNewPending = pending
        let title = String(localized: "更新内容…")
        whatsNewItem?.title = pending ? title + "  ●" : title
        if pending, let item = whatsNewItem {
            let s = NSMutableAttributedString(string: title + "  ", attributes: [.font: NSFont.menuFont(ofSize: 0)])
            s.append(NSAttributedString(string: "●", attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 9)]))
            item.attributedTitle = s
        } else {
            whatsNewItem?.attributedTitle = nil
        }
        updateIcon()
    }

    /// 模板图标加一个红点。模板图会被系统染成单色（红点也会变灰），所以改成按菜单栏当前外观自己上色
    static func badged(_ base: NSImage) -> NSImage {
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceAtop)
            let d = min(rect.width, rect.height) * 0.36
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.maxX - d, y: rect.maxY - d, width: d, height: d)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Knot 图标右边接一个单色小图标（番茄钟计时中）；整张图仍是模板图，颜色跟着菜单栏走
    static func withSymbol(_ base: NSImage, _ symbol: String) -> NSImage {
        guard let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) else { return base }
        let gap: CGFloat = 5
        let h = max(base.size.height, sym.size.height)
        let size = NSSize(width: base.size.width + gap + sym.size.width, height: h)
        let image = NSImage(size: size, flipped: false) { _ in
            base.draw(in: NSRect(x: 0, y: (h - base.size.height) / 2, width: base.size.width, height: base.size.height))
            sym.draw(in: NSRect(x: base.size.width + gap, y: (h - sym.size.height) / 2, width: sym.size.width, height: sym.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    func setClipboardPaused(_ paused: Bool) {
        if items.count > Self.pauseIndex { items[Self.pauseIndex].state = paused ? .on : .off }
    }

    /// elapsed 为空 = 没在录
    func setRecording(_ elapsed: String?) {
        guard let button = statusItem.button else { return }
        recording = elapsed != nil
        if let elapsed {
            statusItem.menu = nil
            let dot = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: String(localized: "录屏中"))?
                .withSymbolConfiguration(.init(paletteColors: [.systemRed]))
            button.image = dot
            button.imagePosition = .imageLeading
            button.title = " " + elapsed
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(stopRecording)
            button.toolTip = String(localized: "录屏中，点一下停止")
        } else {
            button.title = ""
            button.action = nil
            button.target = nil
            statusItem.menu = menu
            updateIcon()
        }
    }

    @objc private func stopRecording() { onStopRecording?() }


    private func updateIcon() {
        guard !recording else { return }
        var image = NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        if let s = pomodoroStatus, let base = image { image = Self.withSymbol(base, s.symbol) }
        if whatsNewPending, let base = image { image = Self.badged(base) }
        statusItem.button?.image = image
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.title = pomodoroStatus.map { " " + $0.text } ?? ""
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        statusItem.button?.toolTip = warning ? String(localized: "Knot：快捷键有冲突，点开菜单查看") : "Knot"
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.delegate = self
        let warn = NSMenuItem(title: String(localized: "快捷键有冲突，去设置里查看…"), action: #selector(openHotkeySettings), keyEquivalent: "")
        warn.target = self
        warn.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        warn.isHidden = !warning
        let warnSeparator = NSMenuItem.separator()
        warnSeparator.isHidden = !warning
        menu.addItem(warn)
        menu.addItem(warnSeparator)
        warningItem = warn
        warningSeparator = warnSeparator
        let toggle = NSMenuItem(title: String(localized: "显示隐藏的图标"), action: #selector(toggleMenuBarItems), keyEquivalent: "")
        let toggleAll = NSMenuItem(title: "", action: #selector(toggleAllMenuBarItems), keyEquivalent: "")
        toggleAll.keyEquivalentModifierMask = .option
        toggleAll.isAlternate = true
        let separator = NSMenuItem.separator()
        for item in [toggle, toggleAll, separator] {
            item.target = self
            item.isHidden = true
            menu.addItem(item)
        }
        hiderItems = [toggle, toggleAll, separator]
        let selectors: [Selector] = [#selector(capture), #selector(record), #selector(captureTranslate), #selector(inputTranslate),
                                     #selector(clipboard), #selector(launcher),
                                     #selector(togglePause), #selector(settings)]
        for (index, selector) in selectors.enumerated() {
            if index == Self.pauseIndex || index == Self.settingsIndex { menu.addItem(.separator()) }
            if index == Self.settingsIndex {
                addCaptions(to: menu)
                addKeepAwake(to: menu)
                addPomodoro(to: menu)
                menu.addItem(.separator())
            }
            let item = NSMenuItem(title: Self.entryTitles[index], action: selector, keyEquivalent: index == Self.settingsIndex ? "," : "")
            item.target = self
            menu.addItem(item)
            items.append(item)
        }
        let whatsNew = NSMenuItem(title: String(localized: "更新内容…"), action: #selector(showWhatsNew), keyEquivalent: "")
        whatsNew.target = self
        menu.addItem(whatsNew)
        whatsNewItem = whatsNew
        let update = NSMenuItem(title: Self.entryTitles[Self.updateIndex], action: #selector(checkUpdates), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        let feedback = NSMenuItem(title: Self.entryTitles[Self.feedbackIndex], action: #selector(feedback), keyEquivalent: "")
        feedback.target = self
        menu.addItem(feedback)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: Self.entryTitles[Self.quitIndex], action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
        self.menu = menu
    }

    /// 截图开始时关掉 Knot 的菜单：菜单开着时鼠标归菜单管，遮罩上没法框选。画面已经定格，菜单还留在截图里
    func closeMenu() {
        closeRequestsForTesting += 1
        menu?.cancelTrackingWithoutAnimation()
    }

    /// 菜单是不是开着
    private(set) var isMenuOpen = false
    private let menuKeyTap = MenuKeyTap()

    // MARK: 双语字幕

    private func addCaptions(to menu: NSMenu) {
        let item = NSMenuItem(title: String(localized: "双语字幕"), action: #selector(toggleCaptions), keyEquivalent: "")
        item.target = self
        item.toolTip = String(localized: "把电脑里播放的英文或中文实时转成中英双语字幕")
        menu.addItem(item)
        captionsItem = item
    }

    func setCaptions(active: Bool) { captionsItem?.state = active ? .on : .off }

    @objc private func toggleCaptions() { actions.toggleCaptions() }

    // MARK: 保持唤醒

    private func addKeepAwake(to menu: NSMenu) {
        let parent = NSMenuItem(title: KeepAwake.menuTitle(active: false, endsAt: nil), action: nil, keyEquivalent: "")
        parent.submenu = NSMenu()
        menu.addItem(parent)
        keepAwakeItem = parent
        refreshKeepAwake()
    }

    func setKeepAwake(active: Bool, endsAt: Date?) {
        keepAwakeState = (active, endsAt)
        refreshKeepAwake()
    }

    private func refreshKeepAwake() {
        guard let parent = keepAwakeItem, let sub = parent.submenu else { return }
        let (active, endsAt) = keepAwakeState
        parent.title = KeepAwake.menuTitle(active: active, endsAt: endsAt)
        parent.state = active ? .on : .off
        sub.removeAllItems()
        for (i, d) in KeepAwake.durations.enumerated() {
            let item = NSMenuItem(title: KeepAwake.durationTitle(d), action: #selector(keepAwakeChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = active && d == nil && endsAt == nil ? .on : .off
            sub.addItem(item)
        }
        if active {
            sub.addItem(.separator())
            let off = NSMenuItem(title: String(localized: "关闭"), action: #selector(keepAwakeOff), keyEquivalent: "")
            off.target = self
            sub.addItem(off)
        }
    }

    // MARK: 番茄钟

    private func addPomodoro(to menu: NSMenu) {
        let parent = NSMenuItem(title: String(localized: "番茄钟"), action: nil, keyEquivalent: "")
        parent.submenu = NSMenu()
        menu.addItem(parent)
        pomodoroItem = parent
        refreshPomodoro()
    }

    /// 番茄钟状态变了、或者每秒走一下
    func setPomodoro(menuTitle: String, status: Pomodoro.Status?, state: Pomodoro.State) {
        pomodoroItem?.title = menuTitle
        let stateChanged = state != pomodoroState
        pomodoroState = state
        if pomodoroStatus != status {
            pomodoroStatus = status
            updateIcon()
        }
        if stateChanged { refreshPomodoro() }
    }

    private func refreshPomodoro() {
        guard let parent = pomodoroItem, let sub = parent.submenu else { return }
        parent.state = pomodoroState == .idle ? .off : .on
        sub.removeAllItems()
        func add(_ title: String, _ sel: Selector) {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            sub.addItem(item)
        }
        switch pomodoroState {
        case .idle: add(String(localized: "开始专注"), #selector(pomodoroToggle))
        case .running: add(String(localized: "暂停"), #selector(pomodoroToggle))
        case .paused: add(String(localized: "继续"), #selector(pomodoroToggle))
        }
        if pomodoroState != .idle {
            add(String(localized: "跳过"), #selector(pomodoroSkip))
            add(String(localized: "停止"), #selector(pomodoroStop))
        }
    }

    @objc private func pomodoroToggle() { actions.pomodoroToggle() }
    @objc private func pomodoroSkip() { actions.pomodoroSkip() }
    @objc private func pomodoroStop() { actions.pomodoroStop() }

    @objc private func keepAwakeChosen(_ sender: NSMenuItem) { actions.keepAwake(KeepAwake.durations[sender.tag]) }
    @objc private func keepAwakeOff() { actions.stopKeepAwake() }

    @objc private func capture() { actions.capture() }
    @objc private func record() { actions.record() }
    @objc private func captureTranslate() { actions.captureTranslate() }
    @objc private func inputTranslate() { actions.inputTranslate() }
    @objc private func clipboard() { actions.clipboard() }
    @objc private func launcher() { actions.launcher() }
    @objc private func checkUpdates() { actions.checkUpdates() }
    @objc private func feedback() { actions.feedback() }
    @objc private func showWhatsNew() { actions.whatsNew() }
    @objc private func togglePause() { actions.toggleClipboardPause() }
    @objc private func settings() { actions.settings() }
    @objc private func openHotkeySettings() { actions.hotkeySettings() }
    @objc private func toggleMenuBarItems() { actions.toggleMenuBarItems(false) }
    @objc private func toggleAllMenuBarItems() { actions.toggleMenuBarItems(true) }
}

extension MenuBarController: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        menuKeyTap.start()   // 菜单开着时也能按截图快捷键
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        menuKeyTap.stop()
    }
}
