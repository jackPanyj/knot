import AppKit
import SwiftUI

struct GeneralTab: View {
    @ObservedObject var settings: AppSettings

    /// 打开设置时的语言；改了以后显示「重启生效」
    @State private var startLanguage = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system

    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    var body: some View {
        Form {
            Toggle("开机自动启动", isOn: $settings.launchAtLogin)
            LabeledContent("版本 \(UpdateChecker.currentVersion)") {
                HStack {
                    Toggle("自动检查更新", isOn: $settings.autoCheckUpdates)
                    Button("检查更新…") { Task { await UpdateManager.shared?.check(manual: true) } }
                }
            }
            LabeledContent("语言") {
                HStack {
                    Picker("", selection: $settings.appLanguage) {
                        Text("跟随系统").tag(AppLanguage.system)
                        Text(verbatim: "简体中文").tag(AppLanguage.chinese)
                        Text(verbatim: "English").tag(AppLanguage.english)
                    }
                    .labelsHidden().fixedSize()
                    if settings.appLanguage != startLanguage {
                        Button("重启 Knot 生效") { Self.relaunch() }
                    }
                }
            }
            Picker("启动器大小", selection: $settings.launcherSize) {
                ForEach(LauncherSize.allCases) { s in
                    Text(s == .standard ? String(localized: "标准（和 Raycast 默认一样）") : s.title).tag(s)
                }
            }
        }
        .formStyle(.grouped)
    }
}
