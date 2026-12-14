import AppKit

/// 菜单栏里各项被点击时要做的事
struct MenuActions {
    var capture: () -> Void = {}
    var record: () -> Void = {}
    var captureTranslate: () -> Void = {}
    var inputTranslate: () -> Void = {}
    var clipboard: () -> Void = {}
    var launcher: () -> Void = {}
    var pinClipboard: () -> Void = {}
    var togglePins: () -> Void = {}
    var toggleClipboardPause: () -> Void = {}
    var settings: () -> Void = {}
    var checkUpdates: () -> Void = {}
    var feedback: () -> Void = {}
}

/// 菜单栏图标和菜单
@MainActor
final class MenuBarController: NSObject {
    nonisolated static let entryTitles = [String(localized: "截图"), String(localized: "录屏"), String(localized: "截图翻译"), String(localized: "输入翻译"), String(localized: "剪贴板历史"), String(localized: "启动器"), String(localized: "剪贴板贴到屏幕"), String(localized: "隐藏 / 显示全部钉图"), String(localized: "暂停记录剪贴板"), String(localized: "设置…"), String(localized: "检查更新…"), String(localized: "反馈问题…"), String(localized: "退出 Knot")]
    private static let pauseIndex = 8, settingsIndex = 9, updateIndex = 10, feedbackIndex = 11, quitIndex = 12

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var menu: NSMenu?
    /// 录屏中：图标换成红点 + 计时，点一下停止
    var onStopRecording: (() -> Void)?
    private let actions: MenuActions
    private var items: [NSMenuItem] = []
    private var warning = false

    init(actions: MenuActions) {
        self.actions = actions
        super.init()
        buildMenu()
        updateIcon()
    }

    /// 在菜单项后面显示快捷键文字，例如 "⌃⌘A"
    func setShortcutHints(_ hints: [Int: String]) {
        for (index, hint) in hints where index < items.count {
            items[index].title = Self.entryTitles[index] + (hint.isEmpty ? "" : "    " + hint)
        }
    }

    /// 有快捷键注册失败等问题时，在图标上加提示
    func setWarning(_ on: Bool) {
        warning = on
        updateIcon()
    }

    func setClipboardPaused(_ paused: Bool) {
        if items.count > Self.pauseIndex { items[Self.pauseIndex].state = paused ? .on : .off }
    }

    /// elapsed 为空 = 没在录
    func setRecording(_ elapsed: String?) {
        guard let button = statusItem.button else { return }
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
        let image = warning ? NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Knot") : NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = warning ? String(localized: "Knot：有快捷键注册失败，请到设置里查看") : "Knot"
    }

    private func buildMenu() {
        let menu = NSMenu()
        let selectors: [Selector] = [#selector(capture), #selector(record), #selector(captureTranslate), #selector(inputTranslate),
                                     #selector(clipboard), #selector(launcher), #selector(pinClipboard), #selector(togglePins),
                                     #selector(togglePause), #selector(settings)]
        for (index, selector) in selectors.enumerated() {
            if index == Self.pauseIndex || index == Self.settingsIndex { menu.addItem(.separator()) }
            let item = NSMenuItem(title: Self.entryTitles[index], action: selector, keyEquivalent: index == Self.settingsIndex ? "," : "")
            item.target = self
            menu.addItem(item)
            items.append(item)
        }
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

    @objc private func capture() { actions.capture() }
    @objc private func record() { actions.record() }
    @objc private func captureTranslate() { actions.captureTranslate() }
    @objc private func inputTranslate() { actions.inputTranslate() }
    @objc private func clipboard() { actions.clipboard() }
    @objc private func launcher() { actions.launcher() }
    @objc private func pinClipboard() { actions.pinClipboard() }
    @objc private func togglePins() { actions.togglePins() }
    @objc private func checkUpdates() { actions.checkUpdates() }
    @objc private func feedback() { actions.feedback() }
    @objc private func togglePause() { actions.toggleClipboardPause() }
    @objc private func settings() { actions.settings() }
}
