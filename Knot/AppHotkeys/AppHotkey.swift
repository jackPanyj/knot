import AppKit

/// 窗口摆到主屏哪里
enum WindowAnchor: String, Codable, CaseIterable, Identifiable, Sendable {
    /// 只打开，不动窗口
    case none
    case topLeft, topRight
    /// 贴顶、横向居中
    case top
    case center
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "不摆放")
        case .topLeft: String(localized: "左上角")
        case .topRight: String(localized: "右上角")
        case .top: String(localized: "贴顶居中")
        case .center: String(localized: "屏幕中间")
        }
    }
}

/// 一条 App 快捷键：按下打开（或切到）这个 App，并把窗口摆好
struct AppHotkey: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var bundleID: String
    var name: String
    var combo: KeyCombo?
    var anchor: WindowAnchor = .none
    /// 占主屏可见区域的比例（0.1～1）
    var width: Double = 0.5
    var height: Double = 0.5
}

enum WindowPlacement {
    /// 在主屏可见区域（已扣掉菜单栏和程序坞，AppKit 坐标）里算出窗口位置；不摆放时返回 nil
    static func frame(anchor: WindowAnchor, width: Double, height: Double, in visible: CGRect) -> CGRect? {
        let w = visible.width * clamp(width), h = visible.height * clamp(height)
        let top = visible.maxY - h
        switch anchor {
        case .none: return nil
        case .topLeft: return CGRect(x: visible.minX, y: top, width: w, height: h)
        case .topRight: return CGRect(x: visible.maxX - w, y: top, width: w, height: h)
        case .top: return CGRect(x: visible.minX + (visible.width - w) / 2, y: top, width: w, height: h)
        case .center: return CGRect(x: visible.minX + (visible.width - w) / 2, y: visible.minY + (visible.height - h) / 2, width: w, height: h)
        }
    }

    /// 辅助功能接口的坐标：主屏左上角为原点，y 向下
    static func axRect(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    private static func clamp(_ r: Double) -> Double { min(max(r, 0.1), 1) }
}

enum AppHotkeyConflicts {
    /// 撞了谁：另一条 App 快捷键的名字，或 Knot 功能的名字
    static func find(_ entries: [AppHotkey], knot: [HotkeyAction: KeyCombo]) -> [UUID: String] {
        var out: [UUID: String] = [:]
        for e in entries {
            guard let combo = e.combo else { continue }
            if let action = HotkeyAction.allCases.first(where: { knot[$0] == combo }) {
                out[e.id] = action.title
            } else if let other = entries.first(where: { $0.id != e.id && $0.combo == combo }) {
                out[e.id] = other.name
            }
        }
        return out
    }
}
