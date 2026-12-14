import Testing
import CoreGraphics
@testable import Knot

struct AnnotationRendererTests {
    /// 每个像素 RGBA，行从上到下
    private func pixels(_ img: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: img.width * img.height * 4)
        let ctx = CGContext(data: &data, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return data
    }

    /// (x, y) 用左下原点的像素坐标
    private func rgb(_ px: [UInt8], _ img: CGImage, _ x: Int, _ y: Int) -> (Int, Int, Int) {
        let row = img.height - 1 - y
        let i = (row * img.width + x) * 4
        return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
    }

    private func image(_ w: Int, _ h: Int, fill: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        fill(ctx)
        return ctx.makeImage()!
    }

    private func white(_ w: Int, _ h: Int) -> CGImage {
        image(w, h) { $0.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
    }

    @Test func outputPixelSizeMatchesBase() {
        let base = white(200, 100)
        let out = AnnotationRenderer.render(base: base, shapes: [], scale: 2)
        #expect(out.width == 200 && out.height == 100)
    }

    @Test func rectDrawsColorAtEdge() {
        let base = white(200, 200)
        let shape = Shape(tool: .rect, points: [CGPoint(x: 20, y: 20), CGPoint(x: 120, y: 120)], color: .red, width: .medium)
        let out = AnnotationRenderer.render(base: base, shapes: [shape], scale: 1)
        let px = pixels(out)
        let edge = rgb(px, out, 20, 70)
        #expect(edge.0 > 200 && edge.1 < 100 && edge.2 < 100)
        let inside = rgb(px, out, 70, 70)
        #expect(inside == (255, 255, 255))
    }

    @Test func rectRespectsScale() {
        let base = white(400, 400)
        let shape = Shape(tool: .rect, points: [CGPoint(x: 20, y: 20), CGPoint(x: 120, y: 120)], color: .red, width: .medium)
        let out = AnnotationRenderer.render(base: base, shapes: [shape], scale: 2)
        let px = pixels(out)
        let edge = rgb(px, out, 40, 140)
        #expect(edge.0 > 200 && edge.1 < 100)
    }

    @Test func mosaicChangesPixelsOnlyInsideRegion() {
        // 1 像素棋盘格：打码后块内被平均成灰色
        let base = image(160, 160) { ctx in
            for y in 0..<160 { for x in 0..<160 where (x + y) % 2 == 0 {
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            } }
        }
        let before = pixels(base)
        let shape = Shape(tool: .mosaic, points: [CGPoint(x: 40, y: 40), CGPoint(x: 120, y: 120)], color: .red, width: .medium)
        let out = AnnotationRenderer.render(base: base, shapes: [shape], scale: 1)
        let after = pixels(out)
        #expect(rgb(after, out, 10, 10) == rgb(before, base, 10, 10))
        #expect(rgb(after, out, 150, 150) == rgb(before, base, 150, 150))
        var changed = 0
        for y in 44..<116 { for x in 44..<116 where rgb(after, out, x, y) != rgb(before, base, x, y) { changed += 1 } }
        #expect(changed > 2000)
    }
}
