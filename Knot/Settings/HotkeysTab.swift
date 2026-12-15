import SwiftUI

struct HotkeysTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var status: SettingsStatus

    var body: some View {
        Form {
            ForEach(HotkeyAction.allCases, id: \.self) { action in
                LabeledContent {
                    HStack {
                        if let owner = status.hotkeyConflicts[action] {
                            Text("与 \(owner) 冲突").foregroundStyle(.red).font(.callout)
                            if owner == "Spotlight" {
                                Button("去系统设置关掉") { NSWorkspace.shared.open(SystemShortcuts.settingsURL) }
                                    .help("系统设置 → 键盘 → 键盘快捷键 → Spotlight，关掉「显示 Spotlight 搜索」，或者在这里换一个组合")
                            }
                        } else if status.failedHotkeys.contains(action) {
                            Text("被占用").foregroundStyle(.red).font(.callout)
                        }
                        HotkeyRecorderField(combo: settings.hotkeys[action]) { settings.hotkeys[action] = $0 }
                            .frame(width: 130)
                    }
                } label: {
                    Text(action.title)
                        .foregroundStyle(status.failedHotkeys.contains(action) || status.hotkeyConflicts[action] != nil ? .red : .primary)
                }
            }
            HyperKeySection(settings: settings)
            if let script = status.script { ScriptSection(engine: script, reload: status.reloadScript) }
            Section {
                HStack {
                    Text("点按钮后按下新组合键，esc 取消。").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复默认") { settings.hotkeys = AppSettings.defaultHotkeys }
                }
            }
        }
        .formStyle(.grouped)
    }
}
