import AppKit
import UserNotifications

/// 番茄钟到点：系统通知 + 响一声（系统自带的声音，不占体积）
@MainActor
enum PomodoroNotifier {
    /// 第一次开始时要一下通知权限（之后系统记住，不再问）
    static func prepare() {
        guard !AppDelegate.isRunningTests else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            if !granted { knotLog("pomodoro: notifications not allowed", level: "warn") }
        }
    }

    static func notify(title: String, body: String) {
        guard !AppDelegate.isRunningTests else { return }
        NSSound(named: "Glass")?.play()
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "pomodoro-\(UUID().uuidString)", content: c, trigger: nil))
    }
}
