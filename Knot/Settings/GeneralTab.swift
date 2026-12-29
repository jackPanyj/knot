import AppKit
import SwiftUI

struct GeneralTab: View {
    @ObservedObject var settings: AppSettings

    /// Knot 启动时的语言；和现在选的不一样就显示「重启生效」（换一页再回来也还在）
    private let startLanguage = AppLanguage.atLaunch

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
                        Button("重启 Knot 生效") { AppRelaunch.run() }
                    }
                }
            }
            Picker("启动器大小", selection: $settings.launcherSize) {
                ForEach(LauncherSize.allCases) { s in
                    Text(s == .standard ? String(localized: "标准（和 Raycast 默认一样）") : s.title).tag(s)
                }
            }
            Section("番茄钟") {
                PomodoroDurations(pomodoro: .shared)
            }
            Section {
                LabeledContent("命令行工具") {
                    HStack {
                        if let p = cliPath { Text(p).font(.system(size: 11.5).monospaced()).foregroundStyle(.secondary) }
                        Button(cliPath == nil ? String(localized: "安装") : String(localized: "重新安装")) { installCLI() }
                    }
                }
                LabeledContent("AI 技能") {
                    HStack {
                        if skillInstalled { Text("已装到 Claude Code").foregroundStyle(.secondary) }
                        Button(skillInstalled ? String(localized: "更新") : String(localized: "装到 Claude Code")) { installSkill() }
                    }
                }
                Toggle("允许命令行截屏和录屏", isOn: $settings.allowCLICapture)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("在终端里用 knot compress、knot gif、knot ocr 等命令压缩视频、转格式、识别文字，输入 knot help 看全部。装了 AI 技能后，可以直接让 Claude Code 帮你调用。")
                    Text("允许命令行截屏和录屏：knot capture --full、knot record --full 不用你点就能截、录整个屏幕，适合远程操作和 AI。打开后，这台 Mac 上能运行命令的程序都能这样做。")
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            cliPath = CLIInstaller.installed()?.path
            skillInstalled = CLIInstaller.skillInstalled()
        }
    }

    @State private var cliPath: String?
    @State private var skillInstalled = false

    private func installCLI() {
        guard let exe = Bundle.main.executableURL else { return }
        let dest = CLIInstaller.install(executable: exe) ?? CLIInstaller.installWithAdmin(executable: exe)
        cliPath = dest?.path
        if dest == nil, let other = CLIInstaller.defaultCandidates.map({ $0.appendingPathComponent("knot") }).first(where: CLIInstaller.isForeign) {
            ScriptAlert.show(String(localized: "\(other.path) 是别的软件的命令，没有覆盖"))
        }
        knotLog("cli install: \(dest?.path ?? "failed")")
    }

    private func installSkill() {
        skillInstalled = (try? CLIInstaller.installSkill(into: CLIInstaller.claudeSkillsDirectory)) != nil
    }
}

/// 番茄钟的三个时长（分钟）
private struct PomodoroDurations: View {
    @ObservedObject var pomodoro: Pomodoro

    var body: some View {
        Stepper(value: $pomodoro.focusMinutes, in: 5...120, step: 5) { Text("专注 \(pomodoro.focusMinutes) 分钟") }
        Stepper(value: $pomodoro.shortBreakMinutes, in: 1...30) { Text("短休息 \(pomodoro.shortBreakMinutes) 分钟") }
        Stepper(value: $pomodoro.longBreakMinutes, in: 5...60, step: 5) { Text("每 4 个番茄后长休息 \(pomodoro.longBreakMinutes) 分钟") }
    }
}
