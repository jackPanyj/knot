import AppKit
import CoreGraphics

typealias RGB = (CGFloat, CGFloat, CGFloat)
func knot(_ t: CGFloat) -> (CGPoint, CGFloat) {
    (CGPoint(x: sin(t) + 2 * sin(2 * t), y: cos(t) - 2 * cos(2 * t)), -sin(3 * t))
}
func mix(_ a: RGB, _ b: RGB, _ f: CGFloat) -> RGB { (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f) }
func cg(_ c: RGB, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: a) }

let warm: RGB = (0.99, 0.80, 0.32), mid: RGB = (1.00, 0.58, 0.20), hot: RGB = (1.00, 0.34, 0.30)
/// 沿线一圈来回渐变（首尾同色，没有接缝）
func colorAt(_ f: CGFloat) -> RGB {
    let p = (1 - cos(2 * .pi * f)) / 2          // 0 → 1 → 0
    return p < 0.5 ? mix(warm, mid, p * 2) : mix(mid, hot, (p - 0.5) * 2)
}

func render(size: Int, out: String, template: Bool) {
    let S = CGFloat(size), k = S / 1024
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let top: RGB = (0.17, 0.17, 0.19), bottom: RGB = (0.085, 0.085, 0.095)
    func bgAt(_ y: CGFloat) -> CGColor { cg(mix(bottom, top, max(0, min(1, (y - tile.minY) / tile.height)))) }
    let radius = 185 * k
    if !template {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k, color: CGColor(gray: 0, alpha: 0.45))
        ctx.addPath(CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.setFillColor(cg(bottom)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.clip()
        let g = CGGradient(colorsSpace: nil, colors: [cg(top), cg(bottom)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.07)); ctx.setLineWidth(3 * k)
        ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 1.5 * k, dy: 1.5 * k), cornerWidth: radius - 1, cornerHeight: radius - 1, transform: nil)); ctx.strokePath()
        ctx.restoreGState()
    }
    // 采样 + 居中
    let n = 2000
    var raw: [(CGPoint, CGFloat)] = (0...n).map { knot(CGFloat($0) / CGFloat(n) * 2 * .pi) }
    let xs = raw.map(\.0.x), ys = raw.map(\.0.y)
    let cx = (xs.min()! + xs.max()!) / 2, cy = (ys.min()! + ys.max()!) / 2
    let span = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
    let line = (template ? 86 : 60) * k, gap = line + (template ? 70 : 44) * k
    let scale = ((template ? 1024 : 824) * k - line - (template ? 40 : 170) * k) / span
    raw = raw.map { (CGPoint(x: S / 2 + ($0.0.x - cx) * scale, y: S / 2 + ($0.0.y - cy) * scale), $0.1) }
    let pts = raw.map(\.0), zs = raw.map(\.1)

    func strokeRange(_ r: ClosedRange<Int>, width: CGFloat, color: (Int) -> CGColor, cap: CGLineCap) {
        // 一小段一小段画颜色（渐变），中间用 round cap 接上不会断
        for i in r.lowerBound..<r.upperBound {
            let a = pts[(i % n + n) % n], b = pts[((i + 1) % n + n) % n]
            ctx.setStrokeColor(color(i)); ctx.setLineWidth(width); ctx.setLineCap(cap)
            ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
        }
    }
    func colorIdx(_ i: Int) -> CGColor { template ? CGColor(gray: 0, alpha: 1) : cg(colorAt(CGFloat((i % n + n) % n) / CGFloat(n))) }
    // 1. 整根线
    strokeRange(0...n, width: line, color: colorIdx, cap: .round)
    // 2. 找交叉点（t 相距远、但两段线相交）
    func inter(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> Bool {
        func ccw(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Bool { (c.y - a.y) * (b.x - a.x) > (b.y - a.y) * (c.x - a.x) }
        return ccw(p1, p3, p4) != ccw(p2, p3, p4) && ccw(p1, p2, p3) != ccw(p1, p2, p4)
    }
    var overs: [Int] = []
    for i in 0..<(n - 50) { for j in (i + 50)..<n where (n - j + i) > 50 {
        if inter(pts[i], pts[i + 1], pts[j], pts[j + 1]) { overs.append(zs[i] > zs[j] ? i : j) }
    } }
    // 3. 在上面那根线的交叉处：先用一整段宽底色「切开」下面那根，再把上面这段重画
    let half = Int(Double(n) * 0.045)
    for o in overs {
        let path = CGMutablePath()
        path.move(to: pts[((o - half) % n + n) % n])
        for i in (o - half + 1)...(o + half) { path.addLine(to: pts[(i % n + n) % n]) }
        ctx.addPath(path); ctx.setLineWidth(gap); ctx.setLineCap(.butt); ctx.setLineJoin(.round)
        if template {
            ctx.setBlendMode(.clear); ctx.setStrokeColor(CGColor(gray: 0, alpha: 1)); ctx.strokePath(); ctx.setBlendMode(.normal)
        } else {
            // 缝里重画原来的背景渐变，跟周围完全一致
            ctx.saveGState()
            ctx.replacePathWithStrokedPath(); ctx.clip()
            let g = CGGradient(colorsSpace: nil, colors: [cg(top), cg(bottom)] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
            ctx.restoreGState()
        }
        strokeRange((o - half)...(o + half), width: line, color: colorIdx, cap: .round)
    }
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}

let a = CommandLine.arguments
render(size: Int(a[1])!, out: a[2], template: a.count > 3)
