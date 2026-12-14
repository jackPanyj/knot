import Testing
import AppKit
import Foundation
@testable import Knot

struct ChangelogParseTests {
    let md = """
    # 更新记录 · Changelog

    说明文字

    ## 未发布 · Unreleased

    ### 新功能 · New

    - 还没发的 · Not released

    ## 0.2.4 · 2026-12-15

    ### 新功能 · New

    - 两步验证码命令 · Two-Factor Codes command
    - 小红点 · Update dot

    ### 修复 · Fixed

    - 滚不动 · Scrolling fixed

    ## 0.2.3 · 2026-12-14

    ### 修复 · Fixed

    - 旧的 · Old
    """

    @Test func parsesVersionSection() {
        let g = Changelog.groups(for: "0.2.4", in: md)
        #expect(g.map(\.title) == ["新功能 · New", "修复 · Fixed"])
        #expect(g[0].items == ["两步验证码命令 · Two-Factor Codes command", "小红点 · Update dot"])
        #expect(g[1].items == ["滚不动 · Scrolling fixed"])
        #expect(Changelog.groups(for: "0.2.3", in: md).flatMap(\.items) == ["旧的 · Old"])
        #expect(Changelog.groups(for: "9.9.9", in: md).isEmpty)
    }

    /// 「中文 · English」按界面语言取一半；没有分隔符就原样
    @Test func localizes() {
        #expect(Changelog.localized("两步验证码命令 · Two-Factor Codes command", chinese: true) == "两步验证码命令")
        #expect(Changelog.localized("两步验证码命令 · Two-Factor Codes command", chinese: false) == "Two-Factor Codes command")
        #expect(Changelog.localized("只有中文", chinese: false) == "只有中文")
    }
}

struct WhatsNewDecisionTests {
    /// 新装的（没记录过）不提示；升级了才提示；同一版本看过就不再提示
    @Test func shouldShow() {
        #expect(!WhatsNew.shouldShow(lastSeen: nil, current: "0.2.4"))
        #expect(WhatsNew.shouldShow(lastSeen: "0.2.3", current: "0.2.4"))
        #expect(!WhatsNew.shouldShow(lastSeen: "0.2.4", current: "0.2.4"))
        #expect(!WhatsNew.shouldShow(lastSeen: "0.2.5", current: "0.2.4"))   // 降级不提示
    }

    /// 打包进 App 的 CHANGELOG.md 里有当前版本的说明
    @Test func bundledChangelogHasCurrentVersion() throws {
        let url = try #require(Bundle(for: AppSettings.self).url(forResource: "CHANGELOG", withExtension: "md"))
        let md = try String(contentsOf: url, encoding: .utf8)
        #expect(!Changelog.groups(for: UpdateChecker.currentVersion, in: md).isEmpty)
    }
}

struct WhatsNewMigrationTests {
    /// 第一次带上这个功能时：老用户（之前用过 Knot）也要看到这一版的提示；真正新装的不提示
    @Test func initialLastSeen() {
        #expect(WhatsNew.initialLastSeen(stored: "0.2.3", existingUser: true, current: "0.2.4") == "0.2.3")
        #expect(WhatsNew.initialLastSeen(stored: nil, existingUser: true, current: "0.2.4") == "0")
        #expect(WhatsNew.initialLastSeen(stored: nil, existingUser: false, current: "0.2.4") == "0.2.4")
        #expect(WhatsNew.shouldShow(lastSeen: "0", current: "0.2.4"))
    }
}

@MainActor
struct WhatsNewMenuTests {
    /// 带小红点的菜单栏图标：不能是模板图（模板图会把红点也染成单色），尺寸不变
    @Test func badgedIcon() throws {
        let base = try #require(NSImage(named: "MenuBarIcon"))
        let badged = MenuBarController.badged(base)
        #expect(!badged.isTemplate)
        #expect(badged.size == base.size)
    }

    /// 菜单里有「更新内容…」，有没看过的更新时标题后面带红点
    @Test func menuItem() {
        let m = MenuBarController(actions: MenuActions())
        #expect(m.whatsNewItemTitle == String(localized: "更新内容…"))
        m.setWhatsNew(true)
        #expect(m.whatsNewItemTitle.hasSuffix("●"))
        m.setWhatsNew(false)
        #expect(m.whatsNewItemTitle == String(localized: "更新内容…"))
    }
}
