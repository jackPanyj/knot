// 菜单栏图标隐藏的思路和部分逻辑移植自 Ice（https://github.com/jordanbaird/Ice），
// Copyright © Jordan Baird，GPL-3.0。

import AppKit
import Combine

/// 收起菜单栏图标：在 Knot 图标左边放分隔符，收起时把分隔符拉到 10000 宽，左边的图标就被挤出屏幕。
/// 只用公开 API，不需要辅助功能权限
@MainActor
final class MenuBarHider: NSObject {
    private let settings: AppSettings
    private let defaults: UserDefaults
    private var items: [MenuBarDivider: NSStatusItem] = [:]
    private(set) var sections = MenuBarSections()
    /// 显示 / 收起后通知（Knot 菜单里那一项的文字跟着变）
    var onChange: ((MenuBarSections) -> Void)?
    private var rehideTimer: Timer?
    private var clickMonitor: Any?
    private var observers: Set<AnyCancellable> = []
    /// Knot 图标所在窗口的位置（检查顺序用）
    var knotFrame: () -> CGRect? = { nil }

    init(settings: AppSettings, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
        super.init()
    }

    /// 开始跟着设置走：开关、常隐藏区、收回方式一改就生效
    func start() {
        apply()
        // 启动时菜单栏布局好之后查一次顺序：上次被拖乱的话 Knot 图标正藏在屏幕外
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.checkOrderOnLaunch() }
        settings.$menuBarHiding.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.apply() } }.store(in: &observers)
        settings.$menuBarAlwaysHidden.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.apply() } }.store(in: &observers)
        settings.$menuBarRehide.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.restartRehide() } }.store(in: &observers)
        settings.$menuBarRehideSeconds.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.restartRehide() } }.store(in: &observers)
    }

    /// 锁屏时（自动重启）菜单栏还没显示，读到的位置不准，等解锁后再查
    private func checkOrderOnLaunch() {
        guard ScreenLock.isLocked else { _ = ensureOrder(); return }
        DistributedNotificationCenter.default().publisher(for: ScreenLock.unlocked).first()
            .delay(for: .seconds(1.5), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { _ = self?.ensureOrder() } }
            .store(in: &observers)
    }

    /// 按设置加上 / 去掉分隔符
    func apply() {
        var wanted: [MenuBarDivider] = []
        if settings.menuBarHiding {
            wanted.append(.hidden)
            if settings.menuBarAlwaysHidden { wanted.append(.alwaysHidden) }
        }
        for divider in MenuBarDivider.allCases where !wanted.contains(divider) {
            guard let item = items.removeValue(forKey: divider) else { continue }
            MenuBarLayout.preservingPosition(of: divider.rawValue, in: defaults) { NSStatusBar.system.removeStatusItem(item) }
        }
        for divider in wanted where items[divider] == nil {
            items[divider] = makeItem(divider)
        }
        if !settings.menuBarHiding { sections.hide() }
        knotLog("menu bar hiding \(settings.menuBarHiding ? "on" : "off"), always hidden \(settings.menuBarAlwaysHidden)")
        update()
    }

    private func makeItem(_ divider: MenuBarDivider) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = divider.rawValue
        // 用户把它 ⌘ 拖出过菜单栏的话，重新打开功能时放回来
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(dividerClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        return item
    }

    var isEnabled: Bool { settings.menuBarHiding }

    // MARK: 顺序保护（Ice 的 enforceControlItemOrder 思路，这里靠改位置记录 + 重建分隔符，不用模拟拖动）

    /// a 整个在分隔符右边（收起时分隔符很宽，右边缘以左的都在屏幕外）
    nonisolated static func isRightOf(_ a: CGRect, _ divider: CGRect) -> Bool {
        a.minX >= divider.maxX - 1
    }

    private func frame(_ divider: MenuBarDivider) -> CGRect? {
        guard let f = items[divider]?.button?.window?.frame, f.width > 0 else { return nil }
        return f
    }

    /// Knot 图标要在隐藏分隔符右边、隐藏分隔符要在常隐藏分隔符右边。不对就把分隔符挪回去，返回 false
    @discardableResult
    func ensureOrder() -> Bool {
        var ok = true
        if let knot = knotFrame(), knot.width > 0, let hidden = frame(.hidden), !Self.isRightOf(knot, hidden) {
            knotLog("menu bar order: Knot icon was left of the divider, moving the divider back", level: "error")
            rebuild(.hidden, leftOf: MenuBarLayout.knotName)
            ok = false
        }
        if let hidden = frame(.hidden), let always = frame(.alwaysHidden), !Self.isRightOf(hidden, always) {
            knotLog("menu bar order: always-hidden divider was right of the hidden divider, moving it back", level: "error")
            rebuild(.alwaysHidden, leftOf: MenuBarDivider.hidden.rawValue)
            ok = false
        }
        if !ok { update() }
        return ok
    }

    private func rebuild(_ divider: MenuBarDivider, leftOf name: String) {
        guard let old = items[divider] else { return }
        NSStatusBar.system.removeStatusItem(old)
        MenuBarLayout.placeLeft(of: name, divider: divider, in: defaults)
        items[divider] = makeItem(divider)
    }

    /// includingAlwaysHidden 为空时看 ⌥ 有没有按着
    func toggle(includingAlwaysHidden: Bool? = nil) {
        guard isEnabled else { return }
        let option = includingAlwaysHidden ?? NSEvent.modifierFlags.contains(.option)
        sections.toggle(includingAlwaysHidden: option && items[.alwaysHidden] != nil)
        update()
    }

    func hide() {
        guard sections.anyShown else { return }
        // 顺序被拖乱时先纠正、这次不收：否则 Knot 图标会跟着藏起来，菜单就点不到了
        guard ensureOrder() else { return }
        sections.hide()
        update()
    }

    @objc private func dividerClicked() {
        // 分隔符只有放出来时才看得见：点它 = 收起；按住 ⌥ 点 = 再放出常隐藏区
        if NSEvent.modifierFlags.contains(.option), items[.alwaysHidden] != nil, !sections.alwaysHiddenShown {
            toggle(includingAlwaysHidden: true)
        } else {
            hide()
        }
    }

    private func update() {
        for (divider, item) in items {
            let length = sections.length(of: divider)
            item.length = length
            guard let button = item.button else { continue }
            if length == MenuBarSections.expanded {
                // 拉长时不让它高亮，也不显示图标（Ice 的做法，否则展开瞬间会闪一下）
                button.cell?.isEnabled = false
                button.isHighlighted = false
                button.image = nil
                button.toolTip = nil
            } else {
                button.cell?.isEnabled = true
                let size: CGFloat = divider == .hidden ? 13 : 10
                let image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: String(localized: "收起菜单栏图标"))?
                    .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
                image?.isTemplate = true
                button.image = image
                button.toolTip = divider == .hidden && items[.alwaysHidden] != nil
                    ? String(localized: "点一下收起；按住 ⌥ 点显示常隐藏的图标")
                    : String(localized: "点一下收起")
            }
        }
        restartRehide()
        onChange?(sections)
    }

    // MARK: 自动收回

    /// p 在不在某块屏的菜单栏里（全局坐标，左下原点）
    nonisolated static func isInMenuBar(_ p: CGPoint, screen: CGRect, thickness: CGFloat) -> Bool {
        // 鼠标顶到最上沿时 y 正好等于 maxY，CGRect.contains 不算在内
        p.x >= screen.minX && p.x < screen.maxX && p.y <= screen.maxY && p.y >= screen.maxY - thickness
    }

    /// 菜单栏实际多高：刘海屏比 NSStatusBar 报的 24 点高一截；自动隐藏菜单栏时 visibleFrame 顶到头，就看刘海高度
    nonisolated static func menuBarHeight(frame: CGRect, visible: CGRect, safeTop: CGFloat, thickness: CGFloat) -> CGFloat {
        max(thickness, frame.maxY - visible.maxY, safeTop)
    }

    private static func mouseInMenuBar() -> Bool {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.contains {
            isInMenuBar(p, screen: $0.frame, thickness: menuBarHeight(frame: $0.frame, visible: $0.visibleFrame, safeTop: $0.safeAreaInsets.top,
                                                                      thickness: NSStatusBar.system.thickness))
        }
    }

    private func restartRehide() {
        rehideTimer?.invalidate()
        rehideTimer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        guard sections.anyShown else { return }
        switch settings.menuBarRehide {
        case .off:
            break
        case .smart:
            // 全局鼠标监听不需要辅助功能权限；点在菜单栏里（比如点开别的图标）不收
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard !Self.mouseInMenuBar() else { return }
                    self?.hide()
                }
            }
        case .timed:
            let t = Timer(timeInterval: TimeInterval(max(settings.menuBarRehideSeconds, 1)), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    // 鼠标还在菜单栏里就再等一轮
                    guard !Self.mouseInMenuBar() else { return }
                    self?.hide()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            rehideTimer = t
        }
    }
}
