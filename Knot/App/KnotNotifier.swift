import AppKit
import UserNotifications

/// knot notify：发一条系统通知（带默认提示音）。没给通知权限就在屏幕上提示一下、响一声
@MainActor
enum KnotNotifier {
    static func post(title: String, body: String) {
        guard !AppDelegate.isRunningTests else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            var status = await center.notificationSettings().authorizationStatus
            if status == .notDetermined {
                let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
                status = ok ? .authorized : .denied
            }
            guard status == .authorized || status == .provisional else {
                NSSound(named: "Glass")?.play()
                ScriptAlert.show("\(title)：\(body)")
                return
            }
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = body
            c.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "notify-\(UUID().uuidString)", content: c, trigger: nil))
        }
    }
}
