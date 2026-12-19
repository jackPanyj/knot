import Foundation
import SwiftUI

/// 小组件尺寸（和 iPhone 一样）：小 = 1 格，中 = 横 2 格，大 = 2×2
enum WidgetSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }

    var span: (Int, Int) {
        switch self {
        case .small: (1, 1)
        case .medium: (2, 1)
        case .large: (2, 2)
        }
    }

    var title: String {
        switch self {
        case .small: String(localized: "小")
        case .medium: String(localized: "中")
        case .large: String(localized: "大")
        }
    }

    /// 没设过时的默认尺寸：系统和插件 = 中，天气、日历 = 小
    static func defaultSize(for id: String) -> WidgetSize {
        switch BuiltinWidget(id: id) {
        case .weather?, .calendar?, .pomodoro?: .small
        default: .medium
        }
    }
}

/// 首页 4 列 × 2 排的格子：按顺序逐张放进第一个放得下的位置
struct WidgetGrid: Equatable {
    static let columns = 4
    static let rowsMax = 2

    struct Placement: Equatable {
        var id: String
        var col: Int
        var row: Int
        var w: Int
        var h: Int
    }

    var placements: [Placement] = []
    /// 放不下、不显示的卡
    var hidden: [String] = []
    /// 实际用到的列数、排数（只用了 1 排就整排撑满高度；只用了 3 列就 3 列平分）
    var cols = 0
    var rows = 0

    static func pack(_ ids: [String], size: (String) -> WidgetSize) -> WidgetGrid {
        var used = Array(repeating: Array(repeating: false, count: columns), count: rowsMax)
        var g = WidgetGrid()
        for id in ids {
            let (w, h) = size(id).span
            var spot: (Int, Int)?
            search: for r in 0...(rowsMax - h) {
                for c in 0...(columns - w) {
                    let free = (r..<r + h).allSatisfy { rr in (c..<c + w).allSatisfy { !used[rr][$0] } }
                    if free { spot = (c, r); break search }
                }
            }
            guard let (c, r) = spot else { g.hidden.append(id); continue }
            for rr in r..<r + h { for cc in c..<c + w { used[rr][cc] = true } }
            g.placements.append(Placement(id: id, col: c, row: r, w: w, h: h))
        }
        g.cols = g.placements.map { $0.col + $0.w }.max() ?? 0
        g.rows = g.placements.map { $0.row + $0.h }.max() ?? 0
        return g
    }
}

/// 卡片实际拿到的宽高（去掉启动器缩放后）决定内容多寡：窄 / 宽 × 矮 / 高
struct WidgetFit: Equatable {
    var wide: Bool
    var tall: Bool

    init(wide: Bool, tall: Bool) {
        self.wide = wide
        self.tall = tall
    }

    init(width: CGFloat, height: CGFloat, scale: CGFloat) {
        wide = width / scale >= 260
        tall = height / scale >= 250
    }
}

private struct WidgetFitKey: EnvironmentKey { static let defaultValue = WidgetFit(wide: false, tall: true) }

extension EnvironmentValues {
    var widgetFit: WidgetFit {
        get { self[WidgetFitKey.self] }
        set { self[WidgetFitKey.self] = newValue }
    }
}
