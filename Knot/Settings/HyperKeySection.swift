import AppKit
import SwiftUI

/// 快捷键页里的「Hyper 键」：只有一个开关
struct HyperKeySection: View {
    @ObservedObject var settings: AppSettings
    var karabinerRunning = HyperKeyController.karabinerRunning

    var body: some View {
        Section {
            Toggle("把 Caps Lock 当 Hyper 键（⌘⌥⌃⇧）", isOn: $settings.capsLockHyper)
            if settings.capsLockHyper && !Permissions.accessibility {
                Button("需要辅助功能权限") { Permissions.request(.accessibility) }
                    .foregroundStyle(.red)
            }
            if karabinerRunning {
                Text("Karabiner 正在运行。两个一起改 Caps Lock 会互相干扰，打开前请先退出 Karabiner（或在 Karabiner 里删掉 Caps Lock 那条规则）。")
                    .font(.callout).foregroundStyle(.red)
            }
        } header: {
            Text("Hyper 键")
        } footer: {
            Text("按住 Caps Lock 再按别的键，相当于同时按住 ⌘⌥⌃⇧，适合给脚本里的快捷键用（写成 \"hyper\"）。打开后单独按 Caps Lock 不再切换大小写。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
