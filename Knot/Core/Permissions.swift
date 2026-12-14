import AppKit
import ApplicationServices

enum PermissionKind { case screenRecording, accessibility }

/// 屏幕录制、辅助功能两项权限
enum Permissions {
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
    static var accessibility: Bool { AXIsProcessTrusted() }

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
