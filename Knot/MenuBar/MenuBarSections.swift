// 菜单栏图标隐藏的思路和部分逻辑移植自 Ice（https://github.com/jordanbaird/Ice），
// Copyright © Jordan Baird，GPL-3.0。

import AppKit

/// 自动收回的方式
enum MenuBarRehide: String, CaseIterable, Identifiable, Sendable {
    /// 不自动收回
    case off
    /// 在菜单栏以外的地方点一下就收回（Ice 的「智能」）
    case smart
    /// 鼠标离开菜单栏一段时间后收回
    case timed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: String(localized: "不自动收回")
        case .smart: String(localized: "点菜单栏以外的地方时")
        case .timed: String(localized: "过一段时间后")
        }
    }
}

/// 分隔符：左边的图标归它管。rawValue 是状态栏图标的 autosaveName，系统按它记位置
enum MenuBarDivider: String, CaseIterable, Sendable {
    case hidden = "KnotHidden"
    case alwaysHidden = "KnotAlwaysHidden"
}

/// 两个隐藏区现在是不是放出来了
struct MenuBarSections: Equatable, Sendable {
    /// 收起时分隔符的宽度：足够把左边的图标全挤出屏幕
    static let expanded: CGFloat = 10_000

    private(set) var hiddenShown = false
    private(set) var alwaysHiddenShown = false

    var anyShown: Bool { hiddenShown || alwaysHiddenShown }

    /// includingAlwaysHidden：按住 ⌥ 时连常隐藏区一起放出来
    mutating func toggle(includingAlwaysHidden: Bool) {
        if includingAlwaysHidden {
            if alwaysHiddenShown { hide() } else { hiddenShown = true; alwaysHiddenShown = true }
        } else {
            if hiddenShown { hide() } else { hiddenShown = true }
        }
    }

    mutating func hide() {
        hiddenShown = false
        alwaysHiddenShown = false
    }

    func length(of divider: MenuBarDivider) -> CGFloat {
        let shown = divider == .hidden ? hiddenShown : alwaysHiddenShown
        return shown ? NSStatusItem.variableLength : Self.expanded
    }
}

/// 状态栏图标的位置。系统存在 UserDefaults 的「NSStatusItem Preferred Position <名字>」里，
/// 数值是离屏幕右边缘的点数，越大越靠左
enum MenuBarLayout {
    static let knotName = "Knot"
    static let iceBundleID = "com.jordanbaird.Ice"

    static func key(_ name: String) -> String { "NSStatusItem Preferred Position \(name)" }

    /// Knot 图标以前没起名，系统叫它 Item-0（进程里第一个状态栏图标）。起名时把位置带过去
    static func migrateKnotName(_ d: UserDefaults) {
        guard d.object(forKey: key(knotName)) == nil, let old = d.object(forKey: key("Item-0")) else { return }
        d.set(old, forKey: key(knotName))
    }

    /// 第一次打开隐藏功能时定初始位置。返回 true = Knot 图标的位置改了，要重建它才会挪过去
    @discardableResult
    static func seed(_ d: UserDefaults, ice: UserDefaults?) -> Bool {
        guard d.object(forKey: key(MenuBarDivider.hidden.rawValue)) == nil else { return false }
        if let ice, let hidden = ice.object(forKey: key("HItem")) as? Double {
            // 照搬 Ice：Knot 图标顶替 Ice 图标，原来藏着的图标继续藏着
            d.set(ice.object(forKey: key("SItem")) as? Double ?? max(hidden - 1, 0), forKey: key(knotName))
            d.set(hidden, forKey: key(MenuBarDivider.hidden.rawValue))
            if let always = ice.object(forKey: key("AHItem")) as? Double {
                d.set(always, forKey: key(MenuBarDivider.alwaysHidden.rawValue))
            }
        } else {
            // 和 Ice 第一次启动一样：Knot 图标放最右，分隔符紧挨在左边，用户自己 ⌘ 拖图标过去
            d.set(0, forKey: key(knotName))
            d.set(1, forKey: key(MenuBarDivider.hidden.rawValue))
        }
        return true
    }

    /// 把分隔符放到 name 那个图标紧挨着的左边（顺序被拖乱时纠正用）
    static func placeLeft(of name: String, divider: MenuBarDivider, in d: UserDefaults) {
        d.set(d.double(forKey: key(name)) + 1, forKey: key(divider.rawValue))
    }

    /// 移除状态栏图标时系统会删掉它的位置，存回去，下次加回来还在原处
    static func preservingPosition(of name: String, in d: UserDefaults, _ body: () -> Void) {
        let saved = d.object(forKey: key(name))
        body()
        if let saved { d.set(saved, forKey: key(name)) }
    }

    struct ImportedSettings: Equatable {
        var rehide: MenuBarRehide
        var seconds: Int
        var alwaysHidden: Bool
    }

    /// 用过 Ice 的话，把它的收回方式和常隐藏区开关带过来
    static func iceSettings(_ ice: UserDefaults) -> ImportedSettings? {
        guard ice.object(forKey: key("HItem")) != nil else { return nil }
        let rehide: MenuBarRehide
        if ice.object(forKey: "AutoRehide") as? Bool == false {
            rehide = .off
        } else {
            // Ice：0 智能，1 定时，2 切换 App 时（Knot 没有，按智能算）
            rehide = (ice.object(forKey: "RehideStrategy") as? Int) == 1 ? .timed : .smart
        }
        let seconds = (ice.object(forKey: "RehideInterval") as? Double).map { Int($0.rounded()) } ?? 15
        return ImportedSettings(rehide: rehide, seconds: max(seconds, 1), alwaysHidden: ice.bool(forKey: "EnableAlwaysHiddenSection"))
    }
}
