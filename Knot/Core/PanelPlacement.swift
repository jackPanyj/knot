import CoreGraphics

/// 浮窗放在鼠标旁边，且不超出屏幕可见区域（AppKit 坐标，左下角为原点）
enum PanelPlacement {
    static func origin(for size: CGSize, near point: CGPoint, in visibleFrame: CGRect, gap: CGFloat = 12) -> CGPoint {
        var x = point.x + gap
        var y = point.y - gap - size.height
        if y < visibleFrame.minY {
            // 下方放不下就放到上方
            y = point.y + gap
        }
        x = min(max(x, visibleFrame.minX), visibleFrame.maxX - size.width)
        y = min(max(y, visibleFrame.minY), visibleFrame.maxY - size.height)
        // 比屏幕还大时，至少保证左上角可见
        x = max(x, visibleFrame.minX)
        y = min(y, visibleFrame.maxY - min(size.height, visibleFrame.height))
        return CGPoint(x: x, y: y)
    }

    /// 窗口不在鼠标所在的屏幕上时，返回挪到那块屏幕正中的位置（屏幕放不下就缩小）；已经在那块屏上、或鼠标不在任何屏上时返回 nil。
    /// screens 传各屏幕的可用区域（visibleFrame）。
    static func frameOnScreen(of window: CGRect, mouse: CGPoint, screens: [CGRect]) -> CGRect? {
        guard let target = screens.first(where: { $0.contains(mouse) }) else { return nil }
        if target.contains(CGPoint(x: window.midX, y: window.midY)) { return nil }
        let w = min(window.width, target.width), h = min(window.height, target.height)
        return CGRect(x: target.minX + (target.width - w) / 2, y: target.minY + (target.height - h) / 2, width: w, height: h)
    }
}
