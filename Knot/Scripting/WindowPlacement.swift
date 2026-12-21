import AppKit
import ApplicationServices

/// 窗口摆到主屏哪里（脚本里 at: 的取值）
enum WindowAnchor: String, CaseIterable, Sendable {
    case topLeft, topRight
    /// 贴顶、横向居中
    case top
    case center
    /// 贴左 / 贴右，纵向居中
    case left, right
}

/// 摆放方式：位置 + 占主屏可见区域的比例
struct ScriptPlacement: Equatable, Sendable {
    var anchor: WindowAnchor
    var width: Double
    var height: Double
}

enum WindowPlacement {
    /// 在主屏可见区域（已扣掉菜单栏和程序坞，AppKit 坐标）里算出窗口位置
    static func frame(anchor: WindowAnchor, width: Double, height: Double, in visible: CGRect) -> CGRect {
        let w = visible.width * clamp(width), h = visible.height * clamp(height)
        let top = visible.maxY - h, middleY = visible.minY + (visible.height - h) / 2
        switch anchor {
        case .topLeft: return CGRect(x: visible.minX, y: top, width: w, height: h)
        case .topRight: return CGRect(x: visible.maxX - w, y: top, width: w, height: h)
        case .top: return CGRect(x: visible.minX + (visible.width - w) / 2, y: top, width: w, height: h)
        case .center: return CGRect(x: visible.minX + (visible.width - w) / 2, y: middleY, width: w, height: h)
        case .left: return CGRect(x: visible.minX, y: middleY, width: w, height: h)
        case .right: return CGRect(x: visible.maxX - w, y: middleY, width: w, height: h)
        }
    }

    /// 辅助功能接口的坐标：主屏左上角为原点，y 向下
    static func axRect(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    private static func clamp(_ r: Double) -> Double { min(max(r, 0.1), 1) }

    /// 摆放目标固定是主屏（菜单栏所在那块），算成辅助功能坐标
    @MainActor static func target(_ p: ScriptPlacement) -> CGRect? {
        guard let screen = NSScreen.screens.first else { return nil }
        return axRect(frame(anchor: p.anchor, width: p.width, height: p.height, in: screen.visibleFrame), primaryHeight: screen.frame.height)
    }
}

/// 用辅助功能接口找窗口、挪窗口
@MainActor
enum WindowMover {
    /// 等别的 App 回应辅助功能接口的上限（系统默认 6 秒）。刚启动、正忙的 App 回应很慢，
    /// 这些调用在主线程上，等久了整个 Knot 跟着卡
    nonisolated static let messagingTimeout: Float = 1
    /// 当前最前面那个 App 的焦点窗口摆到指定位置
    static func moveFrontmost(_ p: ScriptPlacement) {
        guard Permissions.accessibility else {
            knotLog("script: moveWindow needs accessibility permission", level: "error")
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication, let window = mainWindow(of: app.processIdentifier),
              let target = WindowPlacement.target(p) else { return }
        place(window, at: target)
    }

    static func mainWindow(of pid: pid_t) -> AXUIElement? {
        guard Permissions.accessibility else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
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
    static func place(_ window: AXUIElement, at rect: CGRect) {
        AXUIElementSetMessagingTimeout(window, messagingTimeout)
        var origin = rect.origin, size = rect.size
        guard let pos = AXValueCreate(.cgPoint, &origin), let sz = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pos)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sz)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pos)
    }
}

/// 打开（或切到）App，等窗口出来后摆好
@MainActor
enum AppOpener {
    /// app：bundle ID（如 com.tdesktop.Telegram）或 App 名字（如 Telegram、微信）
    static func url(for app: String) -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { return url }
        let name = app.hasSuffix(".app") ? app : app + ".app"
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    NSHomeDirectory() + "/Applications"]
        for dir in dirs {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        // 中文名（显示名）：比如「微信」对应 WeChat.app
        for dir in dirs {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let path = dir + "/" + item
                if FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "") == app {
                    return URL(fileURLWithPath: path)
                }
            }
        }
        return nil
    }

    /// 找不到 App 返回 false
    @discardableResult
    static func open(_ app: String, placement: ScriptPlacement?) -> Bool {
        guard let url = url(for: app) else { return false }
        let target = placement.flatMap(WindowPlacement.target)
        if target != nil, !Permissions.accessibility {
            knotLog("script: placing windows needs accessibility permission", level: "error")
        }
        // 已经有窗口：先摆再激活（反过来系统会先切到窗口原来所在的桌面）
        if let target, let bundleID = Bundle(url: url)?.bundleIdentifier,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let window = WindowMover.mainWindow(of: running.processIdentifier) {
            WindowMover.place(window, at: target)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { opened, error in
            if let error { knotLog("script: open \(url.lastPathComponent) failed: \(error.localizedDescription)", level: "error") }
            guard let target, let pid = opened?.processIdentifier else { return }
            Task { @MainActor in await waitAndPlace(pid: pid, at: target) }
        }
        return true
    }

    /// 刚启动或刚重新打开窗口：每 0.1 秒看一次，最多等 3 秒
    private static func waitAndPlace(pid: pid_t, at target: CGRect) async {
        for _ in 0..<30 {
            if let window = WindowMover.mainWindow(of: pid) {
                WindowMover.place(window, at: target)
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
