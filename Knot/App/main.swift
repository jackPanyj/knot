import AppKit

// 改名前的设置、数据要在 AppDelegate 读设置之前搬好
LegacyMigration.run()

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
