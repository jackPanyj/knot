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
}
