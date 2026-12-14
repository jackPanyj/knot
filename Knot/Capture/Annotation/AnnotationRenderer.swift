import AppKit

/// 把标注画到底图上，输出和底图一样大的图
enum AnnotationRenderer {
    static let mosaicBlock: CGFloat = 8

    static func render(base: CGImage, shapes: [Shape], scale: CGFloat) -> CGImage {
        let w = base.width, h = base.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return base }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        for shape in shapes { draw(shape, in: ctx, base: base, scale: scale) }
        return ctx.makeImage() ?? base
    }

    /// 画一个标注；ctx 已经按点坐标缩放好。base 只给马赛克用
    static func draw(_ s: Shape, in ctx: CGContext, base: CGImage?, scale: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let lw = s.width.rawValue
        ctx.setStrokeColor(s.color.cgColor)
        ctx.setFillColor(s.color.cgColor)
        ctx.setLineWidth(lw)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch s.tool {
        case .rect:
            guard s.points.count >= 2 else { return }
            ctx.stroke(rect(s.points[0], s.points[1]))
        case .ellipse:
            guard s.points.count >= 2 else { return }
            ctx.strokeEllipse(in: rect(s.points[0], s.points[1]))
        case .line:
            guard s.points.count >= 2 else { return }
            ctx.strokeLineSegments(between: [s.points[0], s.points[1]])
        case .arrow:
            guard s.points.count >= 2 else { return }
            drawArrow(from: s.points[0], to: s.points[1], width: lw, in: ctx)
        case .pen:
            strokePath(s.points, in: ctx)
        case .highlighter:
            ctx.setLineWidth(lw * 4)
            ctx.setLineCap(.butt)
            ctx.setStrokeColor(s.color.cgColor.copy(alpha: 0.4) ?? s.color.cgColor)
            ctx.setBlendMode(.multiply)
            strokePath(s.points, in: ctx)
        case .mosaic:
            guard s.points.count >= 2, let base else { return }
            drawMosaic(rect(s.points[0], s.points[1]), base: base, scale: scale, in: ctx)
        case .text:
            guard let text = s.text, !text.isEmpty, let origin = s.points.first else { return }
            let attr = NSAttributedString(string: text, attributes: textAttributes(s))
            let size = attr.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            attr.draw(at: CGPoint(x: origin.x, y: origin.y - size.height))
            NSGraphicsContext.restoreGraphicsState()
        case .step:
            guard let c = s.points.first else { return }
            let r = s.width.stepRadius
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let label = NSAttributedString(string: "\(s.stepNumber ?? 1)", attributes: [
                .font: NSFont.systemFont(ofSize: r * 1.15, weight: .bold),
                .foregroundColor: s.color == .white || s.color == .yellow ? NSColor.black : NSColor.white,
            ])
            let size = label.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            label.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    static func textAttributes(_ s: Shape) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: s.width.fontSize, weight: .semibold),
         .foregroundColor: NSColor(cgColor: s.color.cgColor) ?? .red]
    }

    static func textSize(_ s: Shape) -> CGSize {
        NSAttributedString(string: s.text ?? "", attributes: textAttributes(s)).size()
    }

    static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private static func strokePath(_ pts: [CGPoint], in ctx: CGContext) {
        guard let first = pts.first else { return }
        ctx.move(to: first)
        if pts.count == 1 { ctx.addLine(to: first) }
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        ctx.strokePath()
    }

    /// 箭头：头部长度 = 4 × 线宽
    private static func drawArrow(from a: CGPoint, to b: CGPoint, width: CGFloat, in ctx: CGContext) {
        let len = hypot(b.x - a.x, b.y - a.y)
        guard len > 0 else { return }
        let head = min(width * 4 + 6, len)
        let ux = (b.x - a.x) / len, uy = (b.y - a.y) / len
        let base = CGPoint(x: b.x - ux * head, y: b.y - uy * head)
        let half = head * 0.55
        ctx.strokeLineSegments(between: [a, CGPoint(x: base.x + ux * 1, y: base.y + uy * 1)])
        ctx.move(to: b)
        ctx.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
        ctx.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
        ctx.closePath()
        ctx.fillPath()
    }

    /// 马赛克：把底图这块缩小再放大（最近邻），块大小 = 8 点 × scale
    private static func drawMosaic(_ r: CGRect, base: CGImage, scale: CGFloat, in ctx: CGContext) {
        let px = CGRect(x: r.minX * scale, y: CGFloat(base.height) - r.maxY * scale, width: r.width * scale, height: r.height * scale)
            .integral.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height))
        guard px.width >= 1, px.height >= 1, let crop = base.cropping(to: px) else { return }
        let block = mosaicBlock * scale
        let sw = max(1, Int((px.width / block).rounded(.up))), sh = max(1, Int((px.height / block).rounded(.up)))
        guard let small = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .high
        small.draw(crop, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let tiny = small.makeImage() else { return }
        let dest = CGRect(x: px.minX / scale, y: (CGFloat(base.height) - px.maxY) / scale, width: px.width / scale, height: px.height / scale)
        ctx.interpolationQuality = .none
        ctx.clip(to: dest)
        ctx.draw(tiny, in: dest)
    }
}
