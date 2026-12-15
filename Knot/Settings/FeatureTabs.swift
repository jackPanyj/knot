import AppKit
import SwiftUI

/// 设置 → 截图
struct CaptureTab: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("保存") {
                LabeledContent("截图保存到") {
                    HStack {
                        Text(settings.saveDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .lineLimit(1).truncationMode(.middle)
                        Button("选择…") { chooseDirectory() }
                    }
                }
            }
            Section("阴影和圆角") {
                Toggle("单击选中窗口时，带上窗口阴影", isOn: $settings.captureWindowShadow)
                Toggle("框选区域的截图加阴影", isOn: $settings.captureRegionShadow)
                Picker("框选区域的截图圆角", selection: $settings.captureCorner) {
                    ForEach(CaptureCorner.allCases) { Text($0.title).tag($0) }
                }
                Picker("阴影、圆角外面的背景", selection: $settings.captureBackground) {
                    ForEach(CaptureBackground.allCases) { Text($0.title).tag($0) }
                }
                .help("透明：贴进支持透明的地方最好看；白色：有的聊天软件会把透明显示成黑色，选白色")
            }
            Section("背景美化") {
                Picker("背景美化的渐变", selection: $settings.beautifyPreset) {
                    ForEach(BeautifyPreset.allCases) { p in
                        Label { Text(p.title) } icon: { Image(nsImage: BeautifyPreset.swatch(p)) }.tag(p)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveDirectory
        if panel.runModal() == .OK, let url = panel.url { settings.saveDirectory = url }
    }
}

/// 设置 → 录屏
struct RecordTab: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("声音") {
                Toggle("录屏时录系统声音", isOn: $settings.recordSystemAudio)
                if ScreenRecorder.supportsMicAndClicks {
                    Toggle("录屏时录麦克风", isOn: $settings.recordMicrophone)
                }
            }
            Section("画面") {
                if ScreenRecorder.supportsMicAndClicks {
                    Toggle("录屏时显示鼠标点击", isOn: $settings.recordShowClicks)
                }
                Toggle("录屏时显示摄像头小窗", isOn: $settings.recordWebcam)
                Toggle("录屏缩到 1 倍分辨率（文件小很多）", isOn: $settings.recordDownscale)
            }
            Section("开始") {
                Picker("录屏倒计时", selection: $settings.recordCountdown) {
                    Text("不倒计时").tag(0)
                    Text("3 秒").tag(3)
                    Text("5 秒").tag(5)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// 设置 → 菜单栏
struct MenuBarTab: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form { MenuBarHidingSection(settings: settings) }
            .formStyle(.grouped)
    }
}

/// 设置 → 脚本：Hyper 键 + init.js
struct ScriptTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var status: SettingsStatus

    var body: some View {
        Form {
            if let script = status.script { ScriptSection(engine: script, reload: status.reloadScript) }
            HyperKeySection(settings: settings)
        }
        .formStyle(.grouped)
    }
}
