import AppKit
import ApplicationServices

/// 执行一条 App 快捷键：打开或切到 App，等窗口出来后用辅助功能接口摆到主屏
@MainActor
enum AppLauncherPlacer {
    static func run(_ entry: AppHotkey) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.bundleID) else {
            knotLog("app hotkey: \(entry.bundleID) not found", level: "error")
            NSSound.beep()
            return
        }
        // 摆放目标固定是主屏（菜单栏所在那块），和以前 Hammerspoon 的配置一样
        let target = entry.anchor == .none ? nil : NSScreen.screens.first.flatMap { screen in
            WindowPlacement.frame(anchor: entry.anchor, width: entry.width, height: entry.height, in: screen.visibleFrame)
                .map { WindowPlacement.axRect($0, primaryHeight: screen.frame.height) }
        }
        if target != nil, !Permissions.accessibility {
            knotLog("app hotkey: accessibility not granted, opening without placing", level: "error")
        }
        // 已经有窗口：先摆再激活（反过来系统会先切到窗口原来所在的桌面）
        if let target, let running = NSRunningApplication.runningApplications(withBundleIdentifier: entry.bundleID).first,
           let window = mainWindow(of: running.processIdentifier) {
            place(window, at: target)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
            if let error { knotLog("app hotkey: open \(entry.bundleID) failed: \(error.localizedDescription)", level: "error") }
            guard let target, let pid = app?.processIdentifier else { return }
            Task { @MainActor in await waitAndPlace(pid: pid, at: target) }
        }
    }

    /// 刚启动或刚重新打开窗口：每 0.1 秒看一次，最多等 3 秒
    private static func waitAndPlace(pid: pid_t, at target: CGRect) async {
        for _ in 0..<30 {
            if let window = mainWindow(of: pid) {
                place(window, at: target)
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        knotLog("app hotkey: no window for pid \(pid) within 3s")
    }

    private static func mainWindow(of pid: pid_t) -> AXUIElement? {
        guard Permissions.accessibility else { return nil }
        let app = AXUIElementCreateApplication(pid)
        for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attribute as CFString, &value) == .success, let value,
               CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (value as! AXUIElement)
            }
        }
        var windows: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows) == .success,
           let list = windows as? [AXUIElement], let first = list.first {
            return first
        }
        return nil
    }

    /// 先挪位置再改大小，再挪一次：跨屏时有的 App 会按旧屏幕限制尺寸
    private static func place(_ window: AXUIElement, at rect: CGRect) {
        var origin = rect.origin, size = rect.size
        guard let pos = AXValueCreate(.cgPoint, &origin), let sz = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pos)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sz)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pos)
    }
}
