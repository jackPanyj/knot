import AppKit
import CoreGraphics
import Foundation

/// 截图圆角
enum CaptureCorner: String, CaseIterable, Identifiable, Sendable {
    case none, small, medium
    var id: String { rawValue }
    /// 点
    var radius: CGFloat { switch self { case .none: 0; case .small: 6; case .medium: 12 } }
    var title: String {
        switch self {
        case .none: String(localized: "不要")
        case .small: String(localized: "小")
        case .medium: String(localized: "中")
        }
    }
}

/// 带阴影 / 圆角的图，空出来的地方用什么
enum CaptureBackground: String, CaseIterable, Identifiable, Sendable {
    case transparent, white
    var id: String { rawValue }
    var title: String { self == .transparent ? String(localized: "透明") : String(localized: "白色") }
}

struct CaptureStyle: Equatable, Sendable {
    var shadow: Bool
    var corner: CaptureCorner
    var background: CaptureBackground
}

/// 背景美化的渐变
enum BeautifyPreset: String, CaseIterable, Identifiable, Sendable {
    case mist, sunset, ocean, mint, grape, peach, graphite
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mist: String(localized: "雾蓝")
        case .sunset: String(localized: "日落")
        case .ocean: String(localized: "海洋")
        case .mint: String(localized: "薄荷")
        case .grape: String(localized: "葡萄")
        case .peach: String(localized: "蜜桃")
        case .graphite: String(localized: "石墨")
        }
    }
    /// 左上 → 右下的两个颜色（sRGB 0xRRGGBB）
    var colors: (UInt32, UInt32) {
        switch self {
        case .mist: (0xDCE6F2, 0x9DB2CF)
        case .sunset: (0xFF7A59, 0xC2367A)
        case .ocean: (0x2F80ED, 0x56CCF2)
        case .mint: (0x11998E, 0x38EF7D)
        case .grape: (0x7F00FF, 0xE100FF)
        case .peach: (0xFFB88C, 0xDE6262)
        case .graphite: (0x434343, 0x1C1C1C)
        }
    }
}

/// 给截图加阴影、圆角、背景美化（纯 CoreGraphics，复制 / 保存前调用）
enum ImageStyler {
    /// 阴影四周留的边距（点）
    static let shadowMargin: CGFloat = 34
    private static let shadowBlur: CGFloat = 22
    private static let shadowOffsetY: CGFloat = 8

    static func decorate(_ image: CGImage, scale: CGFloat, style: CaptureStyle) -> CGImage {
        guard style.shadow || style.corner != .none else { return image }
        let margin = style.shadow ? (shadowMargin * scale).rounded() : 0
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let canvas = CGSize(width: w + margin * 2, height: h + margin * 2)
        guard let ctx = context(canvas) else { return image }
        if style.background == .white {
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: canvas))
        }
        let rect = CGRect(x: margin, y: margin, width: w, height: h)
        draw(image, in: rect, radius: style.corner.radius * scale, shadow: style.shadow, scale: scale, ctx: ctx)
        return ctx.makeImage() ?? image
    }

    /// 复制 / 保存时的最终样子。单击选的窗口自带系统圆角，按设置在四周加上窗口阴影、处理背景；框选区域按设置加阴影、圆角
    static func output(_ image: CGImage, scale: CGFloat, isWindow: Bool, windowShadow: Bool = false, style: CaptureStyle) -> CGImage {
        guard isWindow else { return decorate(image, scale: scale, style: style) }
        if windowShadow { return addWindowShadow(image, scale: scale, background: style.background) }
        guard style.background == .white, image.alphaInfo != .none, image.alphaInfo != .noneSkipLast, image.alphaInfo != .noneSkipFirst,
              let ctx = context(CGSize(width: image.width, height: image.height)) else { return image }
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage() ?? image
    }

    /// 按窗口本来的轮廓（系统圆角）加阴影：画布往外扩，窗口本身不缩
    private static func addWindowShadow(_ image: CGImage, scale: CGFloat, background: CaptureBackground) -> CGImage {
        let margin = (shadowMargin * scale).rounded()
        let canvas = CGSize(width: CGFloat(image.width) + margin * 2, height: CGFloat(image.height) + margin * 2)
        guard let ctx = context(canvas) else { return image }
        if background == .white {
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: canvas))
        }
        ctx.setShadow(offset: CGSize(width: 0, height: -shadowOffsetY * scale), blur: shadowBlur * scale,
                      color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
        ctx.draw(image, in: CGRect(x: margin, y: margin, width: CGFloat(image.width), height: CGFloat(image.height)))
        return ctx.makeImage() ?? image
    }

    /// 背景美化时四周的边距（像素）
    static func beautifyPadding(width: Int, height: Int, scale: CGFloat) -> CGFloat {
        max(48 * scale, CGFloat(min(width, height)) * 0.08).rounded()
    }

    /// 渐变背景 + 边距 + 圆角 + 阴影
    static func beautify(_ image: CGImage, scale: CGFloat, preset: BeautifyPreset) -> CGImage {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let pad = beautifyPadding(width: image.width, height: image.height, scale: scale)
        let canvas = CGSize(width: w + pad * 2, height: h + pad * 2)
        guard let ctx = context(canvas) else { return image }
        let (a, b) = preset.colors
        let colors = [color(a), color(b)] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: canvas.height), end: CGPoint(x: canvas.width, y: 0), options: [])
        }
        draw(image, in: CGRect(x: pad, y: pad, width: w, height: h), radius: 10 * scale, shadow: true, scale: scale, ctx: ctx)
        return ctx.makeImage() ?? image
    }

    private static func draw(_ image: CGImage, in rect: CGRect, radius: CGFloat, shadow: Bool, scale: CGFloat, ctx: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if shadow {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -shadowOffsetY * scale), blur: shadowBlur * scale,
                          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
            ctx.addPath(path)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }

    private static func context(_ size: CGSize) -> CGContext? {
        CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension BeautifyPreset {
    /// 设置里显示的小色块
    @MainActor static func swatch(_ p: BeautifyPreset) -> NSImage {
        let img = NSImage(size: NSSize(width: 28, height: 16), flipped: false) { r in
            let (a, b) = p.colors
            let c = { (h: UInt32) in NSColor(srgbRed: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1) }
            NSGradient(starting: c(a), ending: c(b))?.draw(in: NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4), angle: -30)
            return true
        }
        return img
    }
}
