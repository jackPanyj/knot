import AppKit
import ScreenCaptureKit

enum CaptureError: Error { case noPermission, windowNotFound }

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}

enum ScreenCapturer {
    /// 每块屏截一张（不含鼠标）。截图遮罩是截完才出现的，所以 Knot 自己的翻译窗口、钉图照样截得到
    /// sRGB：取色用，让系统直接换算好。先按屏幕自己的色彩空间存成 8 位再换算，约三分之一的颜色会差 1
    /// only：只截这一块屏
    static func freezeAll(sRGB: Bool = false, only: CGDirectDisplayID? = nil) async throws -> [FrozenScreen] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screens = await MainActor.run {
            NSScreen.screens.compactMap { s in s.displayID.map { ($0, s.frame, s.backingScaleFactor) } }
        }
        var out: [FrozenScreen] = []
        for display in content.displays where only == nil || display.displayID == only {
            guard let info = screens.first(where: { $0.0 == display.displayID }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(info.1.width * info.2)
            config.height = Int(info.1.height * info.2)
            config.showsCursor = false
            config.captureResolution = .best
            if sRGB { config.colorSpaceName = CGColorSpace.sRGB }
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            out.append(FrozenScreen(displayID: display.displayID, frame: info.1, scale: info.2, image: image))
        }
        return out
    }

    /// 普通窗口可选；自己的浮动窗口（翻译窗口、钉图）也可选；菜单栏、别人的悬浮层不选
    nonisolated static func isSelectable(layer: Int, owner: pid_t, me: pid_t) -> Bool {
        if layer == 0 { return true }
        return owner == me && layer > 0 && layer < Int(CGWindowLevelForKey(.mainMenuWindow))
    }

    /// 屏幕上可以单击选中的窗口，最前的在前
    static func windows() async throws -> [WindowTarget] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let mainHeight = await MainActor.run { NSScreen.screens.first?.frame.height ?? 0 }
        return list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int, let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                  isSelectable(layer: layer, owner: owner, me: myPID),
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"], w > 40, h > 40 else { return nil }
            // CG 窗口坐标是左上原点，换成 AppKit 左下原点
            let frame = CGRect(x: x, y: mainHeight - y - h, width: w, height: h)
            return WindowTarget(windowID: id, frame: frame, title: info[kCGWindowName as String] as? String)
        }
    }

    /// 单独截一个窗口（不受遮挡影响），shadow 决定要不要窗口阴影
    static func captureWindow(_ id: CGWindowID, scale: CGFloat) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.windowNotFound }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * scale)
        config.height = Int(window.frame.height * scale)
        config.showsCursor = false
        // 要阴影也不在这里带：系统会把窗口连阴影一起缩进同样大的图里，窗口就变小、发糊了；导出时再加
        config.ignoreShadowsSingleWindow = true
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
