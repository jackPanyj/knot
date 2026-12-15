import AppKit
import SwiftUI

/// 设置 → 菜单栏 里的「菜单栏图标」一节
struct MenuBarHidingSection: View {
    @ObservedObject var settings: AppSettings
    /// Ice 在运行时提示先退出（两个一起管菜单栏会互相干扰）
    var iceRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MenuBarLayout.iceBundleID).isEmpty

    static let secondChoices = [5, 10, 15, 30, 60]

    var body: some View {
        Section("菜单栏图标") {
            Toggle("收起不常用的菜单栏图标", isOn: $settings.menuBarHiding)
            if settings.menuBarHiding {
                Toggle("常隐藏区（按住 ⌥ 才显示）", isOn: $settings.menuBarAlwaysHidden)
                Picker("自动收回", selection: $settings.menuBarRehide) {
                    ForEach(MenuBarRehide.allCases) { Text($0.title).tag($0) }
                }
                if settings.menuBarRehide == .timed {
                    Picker("鼠标离开菜单栏后", selection: $settings.menuBarRehideSeconds) {
                        ForEach(Self.secondChoices, id: \.self) { Text("\($0) 秒").tag($0) }
                    }
                }
                Text("先点 Knot 菜单里的「显示隐藏的图标」，再按住 ⌘ 拖动菜单栏图标：放到 ‹ 左边的会被收起。点 ‹ 或用快捷键收起。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if iceRunning {
                Text("Ice 正在运行，和这个功能一起用会互相干扰，请先退出 Ice。")
                    .font(.callout).foregroundStyle(.red)
            }
        }
    }
}
