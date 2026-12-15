import Testing
import Foundation
import AppKit
import SwiftUI
@testable import Knot

struct SettingsPageTests {
    @Test func sidebarOrder() {
        #expect(SettingsPage.allCases.map(\.title) == ["通用", "快捷键", "截图", "录屏", "翻译", "剪贴板", "小组件", "AI", "两步验证",
                                                       "菜单栏", "脚本", "权限"])
        #expect(Set(SettingsPage.allCases.map(\.icon)).count == SettingsPage.allCases.count)
        #expect(Set(SettingsPage.allCases.map(\.tint)).count == SettingsPage.allCases.count)
    }

    /// 模型列表在设置里是一个文本框：逗号或换行分隔，去空、去重、保持顺序
    @Test func modelListText() {
        #expect(AIProvider.models(fromText: "a, b\nc ,, a\n") == ["a", "b", "c"])
        #expect(AIProvider.text(fromModels: ["a", "b"]) == "a, b")
    }

    @Test func choiceTitles() {
        let p = AIProvider(kind: .deepseek, name: "DeepSeek")
        #expect(AIModelRef(providerID: p.id, model: "deepseek-chat").title(in: [p]) == "DeepSeek · deepseek-chat")
        #expect(AIModelRef(providerID: UUID(), model: "x").title(in: [p]) == "（已删除的服务） · x")
    }
}

/// 每一页都要放得进默认大小的设置窗口：某一页最小高度太大时，窗口会被撑高、内容上下溢出（翻译页出过这事）
@MainActor
struct SettingsPageFitTests {
    @Test func everyPageFitsDefaultWindow() {
        let name = "knot.settings.fit.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: d)
        for page in SettingsPage.allCases {
            let status = SettingsStatus()
            status.page = page
            // 不显示出来，只做排版
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsRoot(settings: settings, status: status, clearClipboard: {}))
            w.setContentSize(NSSize(width: 820, height: 560))
            w.layoutIfNeeded()
            #expect(w.contentView!.fittingSize.height <= 560, "\(page) needs \(w.contentView!.fittingSize.height) pt")
            w.close()
        }
    }
}
