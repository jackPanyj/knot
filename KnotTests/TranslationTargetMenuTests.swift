import AppKit
import SwiftUI
import Testing
@testable import Knot

@MainActor
struct TranslationTargetMenuTests {
    /// 选中的语言要用菜单自己的勾选状态：拿符号图标当勾，macOS 27 默认不显示
    @available(macOS 14.4, *)
    @Test func selectedTargetIsCheckedByState() {
        let model = TranslationViewModel(engines: [])
        model.targetOverride = Locale.Language(identifier: "ja")
        let menu = NSHostingMenu(rootView: TargetLanguageItems(model: model))
        menu.update()
        #expect(menu.items.count == 9)
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["日语"])
        #expect(menu.items.allSatisfy { $0.image == nil })
    }

    /// 点一项就换成它，点「自动」清掉
    @available(macOS 14.4, *)
    @Test func choosingSetsTarget() throws {
        let model = TranslationViewModel(engines: [])
        let menu = NSHostingMenu(rootView: TargetLanguageItems(model: model))
        menu.update()
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["自动"])
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == "英语" }))
        #expect(model.targetOverride == Locale.Language(identifier: "en"))
        menu.performActionForItem(at: 0)
        #expect(model.targetOverride == nil)
    }
}
