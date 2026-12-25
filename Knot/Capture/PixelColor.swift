import AppKit

/// 定格画面里的一个像素（左上角起）
struct PixelPoint: Equatable { var x: Int, y: Int }

extension ScreenGeometry {
    private var pixelsWide: Int { max(1, Int((frame.width * scale).rounded())) }
    private var pixelsHigh: Int { max(1, Int((frame.height * scale).rounded())) }

    /// 超出屏幕的取最近的
    func clamped(_ p: PixelPoint) -> PixelPoint {
        PixelPoint(x: min(max(p.x, 0), pixelsWide - 1), y: min(max(p.y, 0), pixelsHigh - 1))
    }

    /// 全局点坐标（AppKit，y 朝上）下面是哪个像素
    func pixel(at p: CGPoint) -> PixelPoint {
        clamped(PixelPoint(x: Int(((p.x - frame.minX) * scale).rounded(.down)), y: Int(((frame.maxY - p.y) * scale).rounded(.down))))
    }

    /// 像素正中间的全局点坐标
    func center(of p: PixelPoint) -> CGPoint {
        CGPoint(x: frame.minX + (CGFloat(p.x) + 0.5) / scale, y: frame.maxY - (CGFloat(p.y) + 0.5) / scale)
    }
}

extension CGImage {
    /// 某个像素的颜色，按 sRGB（网页、Figma 用的那种）
    func srgbPixel(_ p: PixelPoint) -> RGBA? {
        guard p.x >= 0, p.y >= 0, p.x < width, p.y < height,
              let one = cropping(to: CGRect(x: p.x, y: p.y, width: 1, height: 1)) else { return nil }
        var data = [UInt8](repeating: 0, count: 4)
        let drawn = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return drawn ? RGBA(hex: UInt32(data[0]) << 16 | UInt32(data[1]) << 8 | UInt32(data[2])) : nil
    }
}

/// 放大镜和下面那块说明摆在哪：默认在鼠标右下，靠边时翻到另一侧，不挡住鼠标指着的地方
struct MagnifierLayout: Equatable {
    let box: CGRect
    let label: CGRect

    init(mouse p: CGPoint, side: CGFloat, label size: CGSize, in bounds: CGRect) {
        let gap: CGFloat = 20, spacing: CGFloat = 4, margin: CGFloat = 2
        let w = max(side, size.width), h = side + spacing + size.height
        let onLeft = p.x + gap + w > bounds.maxX - margin
        let x = max(onLeft ? p.x - gap - w : p.x + gap, bounds.minX + margin).rounded()
        let below = p.y - gap - h
        let y = (below >= bounds.minY + margin ? below : min(p.y + gap, bounds.maxY - margin - h)).rounded()
        // 翻到左边时两块都靠右，离鼠标一样近
        label = CGRect(x: onLeft ? x + w - size.width : x, y: y, width: size.width, height: size.height)
        box = CGRect(x: onLeft ? x + w - side : x, y: y + size.height + spacing, width: side, height: side)
    }
}

/// 放大镜下面的说明：色块、色值、坐标（取色时是格式名），能取色时再加一行按键提示；连续取时最下面一行是已经取的
@MainActor struct MagnifierLabel {
    let color: RGBA?
    let value: String
    let trailing: String
    let hint: String?
    var picked: [RGBA] = []
    /// 只画最近的这几个，取得再多也不变宽
    private var shown: ArraySlice<RGBA> { picked.suffix(10) }

    private static let valueAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white]
    private static let trailingAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor.white.withAlphaComponent(0.65)]
    private static let hintAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.white.withAlphaComponent(0.65)]
    private static let pad: CGFloat = 7, swatch: CGFloat = 11, row: CGFloat = 15

    func size(minWidth: CGFloat) -> CGSize {
        let first = Self.swatch + 5 + width(value, Self.valueAttrs) + 10 + width(trailing, Self.trailingAttrs)
        let second = hint.map { width($0, Self.hintAttrs) } ?? 0
        let third = CGFloat(shown.count) * (Self.swatch + 3)
        let rows: CGFloat = 1 + (hint == nil ? 0 : 1) + (shown.isEmpty ? 0 : 1)
        return CGSize(width: max(minWidth, ceil(max(first, second, third)) + Self.pad * 2), height: rows * Self.row + 7)
    }

    func draw(in r: CGRect) {
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        let top = r.maxY - 3.5 - Self.row
        let box = CGRect(x: r.minX + Self.pad, y: top + (Self.row - Self.swatch) / 2, width: Self.swatch, height: Self.swatch)
        if let color { fill(color, in: box) }
        put(value, Self.valueAttrs, x: box.maxX + 5, y: top)
        put(trailing, Self.trailingAttrs, x: r.maxX - Self.pad - width(trailing, Self.trailingAttrs), y: top)
        if let hint { put(hint, Self.hintAttrs, x: r.minX + Self.pad, y: top - Self.row) }
        for (i, c) in shown.enumerated() {
            fill(c, in: CGRect(x: box.minX + CGFloat(i) * (Self.swatch + 3), y: r.minY + 3.5 + (Self.row - Self.swatch) / 2, width: Self.swatch, height: Self.swatch))
        }
    }

    private func fill(_ color: RGBA, in box: CGRect) {
        let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5)
        (NSColor(cgColor: color.cgColor) ?? .black).setFill()
        path.fill()
        // 黑色块在黑底上也看得见
        NSColor.white.withAlphaComponent(0.5).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func width(_ s: String, _ a: [NSAttributedString.Key: Any]) -> CGFloat { (s as NSString).size(withAttributes: a).width }

    private func put(_ s: String, _ a: [NSAttributedString.Key: Any], x: CGFloat, y: CGFloat) {
        let h = (s as NSString).size(withAttributes: a).height
        (s as NSString).draw(at: CGPoint(x: x, y: y + (Self.row - h) / 2), withAttributes: a)
    }
}
