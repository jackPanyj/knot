import Testing
import Foundation
import AppKit
@testable import Knot

struct SmokeTests {
    @Test func appBundleIdentifier() {
        #expect(Bundle.main.bundleIdentifier == "com.jack.knot")
    }

    @Test func menuHasAllEntries() {
        #expect(MenuBarController.entryTitles == ["截图", "录屏", "截图翻译", "输入翻译", "剪贴板历史", "启动器", "剪贴板贴到屏幕", "隐藏 / 显示全部钉图", "暂停记录剪贴板", "设置…", "检查更新…", "反馈问题…", "退出 Knot"])
    }
}

@MainActor
struct BrandingTests {
    @Test func menuBarIconAndAppName() {
        let img = NSImage(named: "MenuBarIcon")
        #expect(img != nil)
        #expect(img?.isTemplate == true)
        #expect(LauncherRoute.home.title == "Knot")
        #expect(ToolCommands.settings.title == "Knot 设置")
    }
}
