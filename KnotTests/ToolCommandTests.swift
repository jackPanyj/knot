import Testing
import Foundation
import SwiftUI
@testable import Knot

@MainActor
struct ToolCommandTests {
    private func vm(_ apps: [AppEntry] = []) -> LauncherViewModel {
        LauncherViewModel(apps: apps, usage: UsageStore(defaults: UserDefaults(suiteName: "jt-cmd-\(UUID().uuidString)")!))
    }

    private func firstCommand(_ m: LauncherViewModel) -> String? {
        m.items.compactMap { if case .command(let c) = $0 { c.id } else { nil } }.first
    }

    /// 启动器里能搜到 Knot 自己的功能：中文、拼音、英文都行
    @Test func findsRecordByChinesePinyinEnglish() {
        let m = vm()
        for q in ["录屏", "luping", "record"] {
            m.query = q
            #expect(firstCommand(m) == "record", "\(q)")
            #expect(m.items.first == .command(ToolCommands.record), "\(q)")
        }
    }

    @Test func otherCommands() {
        let m = vm()
        m.query = "截图"; #expect(firstCommand(m) == "capture")
        m.query = "剪贴板"; #expect(firstCommand(m) == "clipboard")
        m.query = "knot 设置"; #expect(firstCommand(m) == "settings")
        m.query = "jack tools"; #expect(firstCommand(m) == "settings")
    }

    /// 格式转换：中文、拼音、英文、常见格式名都能搜到；不抢「录屏」「gif」原来的位置
    @Test func convertCommand() {
        let m = vm()
        for q in ["格式转换", "geshi", "压缩图片", "压缩视频", "heic", "convert", "compress"] {
            m.query = q
            #expect(firstCommand(m) == "convert", "\(q)")
        }
        m.query = "录屏"; #expect(firstCommand(m) == "record")
        m.query = "gif"; #expect(firstCommand(m) == "record")
    }

    /// 命令放在应用前面（和分组显示顺序一致，选中行才对得上）
    @Test func commandsBeforeApps() {
        let app = AppEntry(name: "Screen Recorder Pro", url: URL(fileURLWithPath: "/Applications/Screen Recorder Pro.app"), bundleID: nil,
                           keys: AppEntry.keys(name: "Screen Recorder Pro", fileName: "Screen Recorder Pro"))
        let m = vm([app])
        m.query = "record"
        let kinds = m.items.map { item -> String in
            switch item { case .command: "cmd"; case .app: "app"; default: "other" }
        }
        #expect(kinds.firstIndex(of: "cmd")! < kinds.firstIndex(of: "app")!)
    }
}

@MainActor
struct CommandHotkeyDisplayTests {
    /// 打开启动器时把各功能当前的快捷键交给界面显示（改了快捷键下次打开就是新的）
    @Test func showPassesCurrentHotkeys() {
        let c = LauncherController(home: { EmptyView() }, detail: { _, _ in EmptyView() })
        var capture = "⌃⌘A"
        c.commandHotkey = { $0 == "capture" ? capture : $0 == "settings" ? "⌘," : nil }
        c.show()
        #expect(c.model.commandHotkeys["capture"] == "⌃⌘A")
        #expect(c.model.commandHotkeys["settings"] == "⌘,")
        #expect(c.model.commandHotkeys["record"] == nil)
        c.close()
        capture = "⌥X"
        c.show()
        #expect(c.model.commandHotkeys["capture"] == "⌥X")
        c.close()
    }
}

@MainActor
struct LauncherOpensWindowTests {
    /// 「Knot 设置」要在启动器关掉之前打开：先关的话焦点还给原来的 App，设置窗口会被它盖住
    @Test func settingsOpensBeforePanelCloses() {
        let c = LauncherController(home: { EmptyView() }, detail: { _, _ in EmptyView() })
        var calls: [(String, Bool)] = []
        c.onToolCommand = { [weak c] id in calls.append((id, c?.isShown ?? false)) }
        c.show()
        c.activate(.command(ToolCommands.settings))
        #expect(calls.count == 1)
        #expect(calls.first?.0 == "settings")
        #expect(calls.first?.1 == true, "打开设置时启动器还开着")
        #expect(c.isShown == false)
    }

    /// 截图、录屏仍然等启动器收起来再执行（要先定格屏幕）
    @Test func captureStillWaitsForPanelToClose() {
        let c = LauncherController(home: { EmptyView() }, detail: { _, _ in EmptyView() })
        var calls: [String] = []
        c.onToolCommand = { calls.append($0) }
        c.show()
        c.activate(.command(ToolCommands.capture))
        #expect(calls.isEmpty)
    }
}
