import AppKit
import ApplicationServices

enum PermissionKind { case screenRecording, accessibility }

/// 屏幕录制、辅助功能两项权限
enum Permissions {
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
    static var accessibility: Bool { AXIsProcessTrusted() }

    /// 系统设置里这项权限叫什么：macOS 27.3 起改名，另有一个「无障碍」页只列读屏这类 App。打开设置用的锚点没变
    static func accessibilityName(on os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> String {
        (os.majorVersion, os.minorVersion) >= (27, 3) ? String(localized: "系统与App保护覆盖") : String(localized: "辅助功能")
    }

    /// 弹系统授权提示（只在第一次有效），并打开系统设置对应页面
    @MainActor
    static func request(_ kind: PermissionKind) {
        switch kind {
        case .screenRecording: _ = CGRequestScreenCaptureAccess()
        case .accessibility:
            let key = "AXTrustedCheckOptionPrompt" as CFString
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
        openSettings(for: kind)
    }

    @MainActor
    static func openSettings(for kind: PermissionKind) {
        let anchor = kind == .screenRecording ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
