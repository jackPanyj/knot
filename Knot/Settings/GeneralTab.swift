import AppKit
import SwiftUI

struct GeneralTab: View {
    @ObservedObject var settings: AppSettings

    private static let targets: [(String, String?)] = [
        (String(localized: "自动（中文 → 英文，其他 → 简体中文）"), nil), ("简体中文", "zh-Hans"), ("English", "en"),
        ("日本語", "ja"), ("한국어", "ko"), ("繁體中文", "zh-Hant"),
    ]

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
            LabeledContent("截图保存到") {
                HStack {
                    Text(settings.saveDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .lineLimit(1).truncationMode(.middle)
                    Button("选择…") { chooseDirectory() }
                }
            }
            Toggle("单击选中窗口时，带上窗口阴影", isOn: $settings.captureWindowShadow)
            Toggle("框选区域的截图加阴影", isOn: $settings.captureRegionShadow)
            Picker("框选区域的截图圆角", selection: $settings.captureCorner) {
                ForEach(CaptureCorner.allCases) { Text($0.title).tag($0) }
            }
            Picker("阴影、圆角外面的背景", selection: $settings.captureBackground) {
                ForEach(CaptureBackground.allCases) { Text($0.title).tag($0) }
            }
            .help("透明：贴进支持透明的地方最好看；白色：有的聊天软件会把透明显示成黑色，选白色")
            Picker("背景美化的渐变", selection: $settings.beautifyPreset) {
                ForEach(BeautifyPreset.allCases) { p in
                    Label { Text(p.title) } icon: { Image(nsImage: BeautifyPreset.swatch(p)) }.tag(p)
                }
            }
            Toggle("录屏时录系统声音", isOn: $settings.recordSystemAudio)
            if ScreenRecorder.supportsMicAndClicks {
                Toggle("录屏时录麦克风", isOn: $settings.recordMicrophone)
                Toggle("录屏时显示鼠标点击", isOn: $settings.recordShowClicks)
            }
            Toggle("录屏缩到 1 倍分辨率（文件小很多）", isOn: $settings.recordDownscale)
            Toggle("录屏时显示摄像头小窗", isOn: $settings.recordWebcam)
            Picker("录屏倒计时", selection: $settings.recordCountdown) {
                Text("不倒计时").tag(0)
                Text("3 秒").tag(3)
                Text("5 秒").tag(5)
            }
            Picker("默认翻译成", selection: $settings.targetLanguageOverride) {
                ForEach(Self.targets, id: \.1) { Text($0.0).tag($0.1) }
            }
            MenuBarHidingSection(settings: settings)
            Section {
                Text("查单词时显示的是「词典」App 排在第一位的词典。想看英汉释义，打开「词典」App → 设置，把「简体中文-英文」拖到最上面。")
                    .font(.callout).foregroundStyle(.secondary)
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
