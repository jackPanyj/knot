import Testing
import Foundation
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
