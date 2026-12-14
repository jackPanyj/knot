import Testing
import CoreGraphics
@testable import Knot

/// 合成的「网页」：每一行都有不同的花纹；blank 里的行是纯白（模拟段落间空白）
private func page(width w: Int, height h: Int, blank: [Range<Int>] = [], seed: UInt32 = 0) -> [UInt8] {
    var px = [UInt8](repeating: 255, count: w * h * 4)
    for y in 0..<h where !blank.contains(where: { $0.contains(y) }) {
        // 每行一个不重复的散列，避免花纹周期性重复
        let hy = (UInt32(truncatingIfNeeded: y) &+ seed &* 7919) &* 2_654_435_761
        for x in 0..<w {
            let i = (y * w + x) * 4
            px[i] = UInt8(truncatingIfNeeded: (hy >> 8) ^ UInt32(x &* 7))
            px[i + 1] = UInt8(truncatingIfNeeded: hy >> 16)
            px[i + 2] = UInt8(truncatingIfNeeded: (hy >> 24) &+ UInt32(x / 5))
            px[i + 3] = 255
        }
    }
    return px
}

private func image(_ px: [UInt8], width w: Int, height h: Int) -> CGImage {
    var copy = px
    let ctx = CGContext(data: &copy, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return ctx.makeImage()!
}

/// 把若干行（上→下）拼成一帧
private func frame(_ rows: [ArraySlice<UInt8>], width w: Int) -> CGImage {
    let all = rows.flatMap { $0 }
    return image(Array(all), width: w, height: all.count / (w * 4))
}

private func rows(_ px: [UInt8], width w: Int, _ r: Range<Int>) -> ArraySlice<UInt8> { px[(r.lowerBound * w * 4)..<(r.upperBound * w * 4)] }

/// 读出整张图的 RGBA（上→下）
private func pixels(_ img: CGImage) -> [UInt8] {
    var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
    let ctx = CGContext(data: &buf, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    return buf
}

struct ScrollStitcherTests {
    let w = 120, vh = 200

    @Test func stitchesPlainScroll() {
        let p = page(width: w, height: 800)
        var s = ScrollStitcher(first: frame([rows(p, width: w, 0..<vh)], width: w))
        #expect(s.add(frame([rows(p, width: w, 120..<(120 + vh))], width: w)) == .appended(120))
        #expect(s.add(frame([rows(p, width: w, 300..<(300 + vh))], width: w)) == .appended(180))
        let out = s.makeImage()!
        #expect(out.height == 500 && s.height == 500)
        #expect(pixels(out) == Array(rows(p, width: w, 0..<500)))
    }

    /// 顶部固定导航栏 + 底部固定栏：只拼中间会动的部分，导航栏只出现一次、底栏在最后
    @Test func keepsFixedHeaderAndFooter() {
        let p = page(width: w, height: 900)
        let header = page(width: w, height: 30, seed: 11)   // 和正文不一样的花纹
        let footer = page(width: w, height: 20, seed: 23)
        func f(_ off: Int) -> CGImage { frame([header[...], rows(p, width: w, off..<(off + 150)), footer[...]], width: w) }
        var s = ScrollStitcher(first: f(0))
        #expect(s.add(f(100)) == .appended(100))
        #expect(s.add(f(190)) == .appended(90))
        let out = pixels(s.makeImage()!)
        let expected = Array(header) + Array(rows(p, width: w, 0..<340)) + footer
        #expect(out == expected)
    }

    @Test func unchangedFrameIsIgnored() {
        let p = page(width: w, height: 400)
        let first = frame([rows(p, width: w, 0..<vh)], width: w)
        var s = ScrollStitcher(first: first)
        #expect(s.add(first) == .unchanged)
        #expect(s.height == vh)
    }

    /// 一下滚太多（没有重叠）：这帧不要，接着从上一帧继续对得上的
    @Test func lostWhenNoOverlapThenRecovers() {
        let p = page(width: w, height: 900)
        var s = ScrollStitcher(first: frame([rows(p, width: w, 0..<vh)], width: w))
        #expect(s.add(frame([rows(p, width: w, 500..<(500 + vh))], width: w)) == .lost)
        #expect(s.add(frame([rows(p, width: w, 150..<(150 + vh))], width: w)) == .appended(150))
        #expect(pixels(s.makeImage()!) == Array(rows(p, width: w, 0..<350)))
    }

    /// 往回滚：忽略，不会重复拼
    @Test func scrollingBackIsIgnored() {
        let p = page(width: w, height: 900)
        var s = ScrollStitcher(first: frame([rows(p, width: w, 0..<vh)], width: w))
        _ = s.add(frame([rows(p, width: w, 150..<(150 + vh))], width: w))
        #expect(s.add(frame([rows(p, width: w, 60..<(60 + vh))], width: w)) == .lost)
        #expect(s.add(frame([rows(p, width: w, 250..<(250 + vh))], width: w)) == .appended(100))
        #expect(pixels(s.makeImage()!) == Array(rows(p, width: w, 0..<450)))
    }

    /// 大段空白不会让它对错位置
    @Test func blankGapsDoNotConfuse() {
        let p = page(width: w, height: 900, blank: [40..<90, 230..<300, 420..<460])
        var s = ScrollStitcher(first: frame([rows(p, width: w, 0..<vh)], width: w))
        #expect(s.add(frame([rows(p, width: w, 110..<(110 + vh))], width: w)) == .appended(110))
        #expect(s.add(frame([rows(p, width: w, 260..<(260 + vh))], width: w)) == .appended(150))
        #expect(pixels(s.makeImage()!) == Array(rows(p, width: w, 0..<460)))
    }
}

/// 真实截屏带细小噪声（颜色转换的抖动）、滚动时右边会出现浮动滚动条
struct ScrollStitcherNoiseTests {
    let w = 160, vh = 220

    /// 每个像素加 ±(0~12) 的噪声，每帧噪声不同
    private func noisy(_ px: ArraySlice<UInt8>, seed: UInt32) -> ArraySlice<UInt8> {
        var out = Array(px); var r = seed &* 747796405 &+ 2891336453
        for i in out.indices where i % 4 != 3 {
            r = r &* 1664525 &+ 1013904223
            let n = Int(r >> 28) - 8   // -8...7
            out[i] = UInt8(clamping: Int(out[i]) + n + (n > 4 ? 5 : 0))
        }
        return out[...]
    }

    /// 右边 8 像素画一条深色竖条（滚动条），位置每帧不同
    private func scroller(_ px: ArraySlice<UInt8>, top: Int) -> ArraySlice<UInt8> {
        var out = Array(px)
        let h = out.count / (w * 4)
        for y in top..<min(h, top + 60) { for x in (w - 8)..<w { let i = (y * w + x) * 4; out[i] = 40; out[i + 1] = 40; out[i + 2] = 40 } }
        return out[...]
    }

    @Test func toleratesNoiseAndScroller() {
        let p = page(width: w, height: 1200, blank: [70..<110, 400..<430])
        func f(_ off: Int, _ seed: UInt32) -> CGImage { frame([scroller(noisy(rows(p, width: w, off..<(off + vh)), seed: seed), top: off / 6)], width: w) }
        var s = ScrollStitcher(first: f(0, 1))
        #expect(s.add(f(0, 2)) == .unchanged)   // 只有噪声不一样 = 没动
        #expect(s.add(f(130, 3)) == .appended(130))
        #expect(s.add(f(300, 4)) == .appended(170))
        #expect(s.add(f(410, 5)) == .appended(110))
        #expect(s.height == 410 + vh)
    }
}
