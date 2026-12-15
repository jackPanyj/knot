import Testing
import AppKit
@testable import Knot

/// 菜单栏图标隐藏（思路来自 Ice：分隔符左边的图标，靠把分隔符拉到 10000 宽挤出屏幕）
@MainActor
struct MenuBarHiderTests {
    private func freshDefaults() -> UserDefaults {
        let name = "knot.menubar.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    // MARK: 分区状态

    @Test func startsHiddenAndExpandsDividers() {
        let s = MenuBarSections()
        #expect(!s.anyShown)
        #expect(s.length(of: .hidden) == MenuBarSections.expanded)
        #expect(s.length(of: .alwaysHidden) == MenuBarSections.expanded)
    }

    /// 普通显示只放出隐藏区；常隐藏区还收着
    @Test func toggleShowsHiddenOnly() {
        var s = MenuBarSections()
        s.toggle(includingAlwaysHidden: false)
        #expect(s.anyShown)
        #expect(s.length(of: .hidden) == NSStatusItem.variableLength)
        #expect(s.length(of: .alwaysHidden) == MenuBarSections.expanded)
        s.toggle(includingAlwaysHidden: false)
        #expect(!s.anyShown)
        #expect(s.length(of: .hidden) == MenuBarSections.expanded)
    }

    /// 按住 ⌥ 显示：两个区都放出来；再按一次全部收起
    @Test func optionShowsBoth() {
        var s = MenuBarSections()
        s.toggle(includingAlwaysHidden: true)
        #expect(s.length(of: .hidden) == NSStatusItem.variableLength)
        #expect(s.length(of: .alwaysHidden) == NSStatusItem.variableLength)
        s.toggle(includingAlwaysHidden: true)
        #expect(!s.anyShown)
        #expect(s.length(of: .alwaysHidden) == MenuBarSections.expanded)
    }

    /// 隐藏区已经显示时按 ⌥：再放出常隐藏区，而不是收起
    @Test func optionWhileHiddenShownRevealsAlwaysHidden() {
        var s = MenuBarSections()
        s.toggle(includingAlwaysHidden: false)
        s.toggle(includingAlwaysHidden: true)
        #expect(s.length(of: .alwaysHidden) == NSStatusItem.variableLength)
        s.hide()
        #expect(!s.anyShown)
    }

    // MARK: 初始位置

    private let iceHidden = "NSStatusItem Preferred Position HItem"

    /// 没用过 Ice：Knot 图标放最右（0），隐藏分隔符紧挨在它左边（1）
    @Test func seedsNextToKnotWithoutIce() {
        let d = freshDefaults()
        #expect(MenuBarLayout.seed(d, ice: nil))
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarLayout.knotName)) == 0)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue)) == 1)
        #expect(d.object(forKey: MenuBarLayout.key(MenuBarDivider.alwaysHidden.rawValue)) == nil)
    }

    /// 用过 Ice：照搬它的位置，Knot 图标顶替 Ice 图标，原来藏着的图标继续藏着
    @Test func seedsFromIceLayout() {
        let d = freshDefaults(), ice = freshDefaults()
        ice.set(382, forKey: iceHidden)
        ice.set(349, forKey: "NSStatusItem Preferred Position SItem")
        ice.set(900, forKey: "NSStatusItem Preferred Position AHItem")
        #expect(MenuBarLayout.seed(d, ice: ice))
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarLayout.knotName)) == 349)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue)) == 382)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarDivider.alwaysHidden.rawValue)) == 900)
    }

    /// 已经有自己的位置（用户拖过）就不动，返回 false = Knot 图标不用挪
    @Test func seedKeepsExistingLayout() {
        let d = freshDefaults(), ice = freshDefaults()
        d.set(500, forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue))
        ice.set(382, forKey: iceHidden)
        #expect(!MenuBarLayout.seed(d, ice: ice))
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue)) == 500)
        #expect(d.object(forKey: MenuBarLayout.key(MenuBarLayout.knotName)) == nil)
    }

    /// Knot 图标以前没起名（系统叫它 Item-0），改名时把用户拖好的位置带过去
    @Test func migratesUnnamedKnotPosition() {
        let d = freshDefaults()
        d.set(334, forKey: "NSStatusItem Preferred Position Item-0")
        MenuBarLayout.migrateKnotName(d)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarLayout.knotName)) == 334)
        d.set(10, forKey: "NSStatusItem Preferred Position Item-0")
        MenuBarLayout.migrateKnotName(d)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarLayout.knotName)) == 334)
    }

    /// 移除状态栏图标时系统会删掉它的位置，要存回去，下次打开功能还在原处
    @Test func removalKeepsPosition() {
        let d = freshDefaults()
        let key = MenuBarLayout.key(MenuBarDivider.hidden.rawValue)
        d.set(382, forKey: key)
        MenuBarLayout.preservingPosition(of: MenuBarDivider.hidden.rawValue, in: d) { d.removeObject(forKey: key) }
        #expect(d.double(forKey: key) == 382)
    }

    /// Ice 的收回设置也一起带过来
    @Test func importsIceSettings() {
        let ice = freshDefaults()
        #expect(MenuBarLayout.iceSettings(ice) == nil)
        ice.set(382, forKey: iceHidden)
        ice.set(true, forKey: "AutoRehide")
        ice.set(1, forKey: "RehideStrategy")
        ice.set(30.0, forKey: "RehideInterval")
        ice.set(true, forKey: "EnableAlwaysHiddenSection")
        let s = MenuBarLayout.iceSettings(ice)
        #expect(s?.rehide == .timed)
        #expect(s?.seconds == 30)
        #expect(s?.alwaysHidden == true)
        ice.set(false, forKey: "AutoRehide")
        #expect(MenuBarLayout.iceSettings(ice)?.rehide == MenuBarRehide.off)
        ice.set(true, forKey: "AutoRehide")
        ice.set(0, forKey: "RehideStrategy")
        #expect(MenuBarLayout.iceSettings(ice)?.rehide == .smart)
    }

    // MARK: 自动收回

    @Test func detectsMouseInMenuBar() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(MenuBarHider.isInMenuBar(CGPoint(x: 700, y: 975), screen: screen, thickness: 24))
        #expect(!MenuBarHider.isInMenuBar(CGPoint(x: 700, y: 900), screen: screen, thickness: 24))
        #expect(!MenuBarHider.isInMenuBar(CGPoint(x: 1600, y: 975), screen: screen, thickness: 24))
    }

    // MARK: 顺序保护

    /// Knot 图标必须整个在分隔符右边，否则收起时会把 Knot 自己也藏掉，再也点不到
    @Test func knotMustBeRightOfDivider() {
        let divider = CGRect(x: 1180, y: 958, width: 24, height: 24)
        #expect(MenuBarHider.isRightOf(CGRect(x: 1210, y: 958, width: 30, height: 24), divider))
        #expect(!MenuBarHider.isRightOf(CGRect(x: 1140, y: 958, width: 30, height: 24), divider))
        // 收起状态：分隔符拉到 10000 宽，右边缘之前的都在屏幕外
        let expanded = CGRect(x: -8790, y: 958, width: 10000, height: 24)
        #expect(MenuBarHider.isRightOf(CGRect(x: 1215, y: 958, width: 30, height: 24), expanded))
        #expect(!MenuBarHider.isRightOf(CGRect(x: -9000, y: 958, width: 30, height: 24), expanded))
    }

    /// 顺序不对时把分隔符放回右邻居紧挨着的左边（位置数值越大越靠左）
    @Test func repairsPositionNextToRightNeighbor() {
        let d = freshDefaults()
        d.set(349, forKey: MenuBarLayout.key(MenuBarLayout.knotName))
        d.set(300, forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue))
        MenuBarLayout.placeLeft(of: MenuBarLayout.knotName, divider: .hidden, in: d)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarDivider.hidden.rawValue)) == 350)
        MenuBarLayout.placeLeft(of: MenuBarDivider.hidden.rawValue, divider: .alwaysHidden, in: d)
        #expect(d.double(forKey: MenuBarLayout.key(MenuBarDivider.alwaysHidden.rawValue)) == 351)
    }

    // MARK: Knot 菜单

    /// 菜单最上面的「显示隐藏的图标」：开了功能才出现，文字跟着状态变
    @Test func knotMenuToggleItem() {
        let m = MenuBarController(actions: MenuActions(), defaults: freshDefaults())
        #expect(m.hiderItemsHidden)
        m.setHiderState(enabled: true, shown: false, alwaysHidden: false)
        #expect(!m.hiderItemsHidden)
        #expect(m.hiderItemTitle == "显示隐藏的图标")
        m.setHiderState(enabled: true, shown: true, alwaysHidden: false)
        #expect(m.hiderItemTitle == "收起菜单栏图标")
        m.setHiderState(enabled: false, shown: false, alwaysHidden: false)
        #expect(m.hiderItemsHidden)
    }

    // MARK: 设置、快捷键、启动器

    @Test func settingsDefaultsAndPersist() {
        let d = freshDefaults()
        let s = AppSettings(defaults: d)
        #expect(s.menuBarHiding == false)
        #expect(s.menuBarAlwaysHidden == false)
        #expect(s.menuBarRehide == .smart)
        #expect(s.menuBarRehideSeconds == 15)
        s.menuBarHiding = true
        s.menuBarAlwaysHidden = true
        s.menuBarRehide = .timed
        s.menuBarRehideSeconds = 30
        let again = AppSettings(defaults: d)
        #expect(again.menuBarHiding && again.menuBarAlwaysHidden)
        #expect(again.menuBarRehide == .timed)
        #expect(again.menuBarRehideSeconds == 30)
    }

    /// 有快捷键可设，但默认不占组合键
    @Test func hotkeyActionWithoutDefault() {
        #expect(HotkeyAction.allCases.contains(.toggleMenuBarItems))
        #expect(AppSettings.defaultHotkeys[.toggleMenuBarItems] == nil)
    }

    @Test func launcherFindsCommand() {
        let m = LauncherViewModel(apps: [], usage: UsageStore(defaults: freshDefaults()))
        for q in ["隐藏图标", "菜单栏图标", "menu bar", "ice"] {
            m.query = q
            let ids = m.items.compactMap { if case .command(let c) = $0 { c.id } else { nil } }
            #expect(ids.first == "toggleMenuBarItems", "\(q)")
        }
    }
}
