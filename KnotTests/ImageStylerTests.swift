import Testing
import CoreGraphics
import Foundation
@testable import Knot

/// 纯色测试图
private func solid(_ w: Int, _ h: Int, r: UInt8 = 255, g: UInt8 = 0, b: UInt8 = 0) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

/// 取某个像素（x, y 以左上为原点）的 RGBA
private func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
    var buf = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &buf, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    return (buf[0], buf[1], buf[2], buf[3])
}

struct ImageStylerTests {
    /// 什么效果都不开：原图原样返回
    @Test func plainIsUnchanged() {
        let img = solid(200, 100)
        let out = ImageStyler.decorate(img, scale: 2, style: CaptureStyle(shadow: false, corner: .none, background: .transparent))
        #expect(out.width == 200 && out.height == 100)
        #expect(pixel(out, 0, 0).a == 255)
    }

    /// 圆角：角上透明，中间不变，尺寸不变
    @Test func roundedCorners() {
        let out = ImageStyler.decorate(solid(200, 100), scale: 2, style: CaptureStyle(shadow: false, corner: .medium, background: .transparent))
        #expect(out.width == 200 && out.height == 100)
        #expect(pixel(out, 0, 0).a == 0)
        let c = pixel(out, 100, 50)
        #expect(c.r == 255 && c.a == 255)
    }

    /// 圆角 + 白底：角上是白色
    @Test func whiteBackgroundFillsCorners() {
        let out = ImageStyler.decorate(solid(200, 100), scale: 2, style: CaptureStyle(shadow: false, corner: .medium, background: .white))
        let p = pixel(out, 0, 0)
        #expect(p.a == 255 && p.r == 255 && p.g == 255 && p.b == 255)
    }

    /// 阴影：四周加边距，最外圈透明，中间是原图
    @Test func shadowAddsMargin() {
        let out = ImageStyler.decorate(solid(200, 100), scale: 2, style: CaptureStyle(shadow: true, corner: .none, background: .transparent))
        let m = Int(ImageStyler.shadowMargin * 2)
        #expect(out.width == 200 + 2 * m && out.height == 100 + 2 * m)
        #expect(pixel(out, 0, 0).a == 0)
        let c = pixel(out, out.width / 2, out.height / 2)
        #expect(c.r == 255 && c.g == 0 && c.a == 255)
        // 原图下方是阴影（半透明黑），不是全透明
        #expect(pixel(out, out.width / 2, m + 100 + 8).a > 0)
    }

    /// 阴影 + 白底：整张不透明
    @Test func shadowOnWhite() {
        let out = ImageStyler.decorate(solid(200, 100), scale: 2, style: CaptureStyle(shadow: true, corner: .small, background: .white))
        #expect(pixel(out, 0, 0) == (255, 255, 255, 255))
    }

    /// 背景美化：外面一圈渐变（不透明），中间是原图
    @Test func beautifyAddsGradientPadding() {
        let img = solid(400, 200)
        let out = ImageStyler.beautify(img, scale: 2, preset: .sunset)
        #expect(out.width > 400 && out.height > 200)
        #expect(pixel(out, 2, 2).a == 255)
        let c = pixel(out, out.width / 2, out.height / 2)
        #expect(c.r == 255 && c.g == 0 && c.b == 0)
        #expect(pixel(out, 2, 2) != pixel(out, out.width - 3, out.height - 3))   // 是渐变，不是纯色
    }

    @Test func allPresetsRender() {
        for p in BeautifyPreset.allCases {
            #expect(ImageStyler.beautify(solid(60, 40), scale: 1, preset: p).width > 60)
        }
    }
}

@MainActor
struct CaptureStyleSettingsTests {
    @Test func defaults() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-style-\(UUID())")!)
        #expect(s.captureRegionShadow == false)
        #expect(s.captureCorner == .none)
        #expect(s.captureBackground == .transparent)
        #expect(s.beautifyPreset == .mist)
    }

    @Test func persists() {
        let d = UserDefaults(suiteName: "knot-style-\(UUID())")!
        let s = AppSettings(defaults: d)
        s.captureRegionShadow = true; s.captureCorner = .small; s.captureBackground = .white; s.beautifyPreset = .ocean
        let again = AppSettings(defaults: d)
        #expect(again.captureRegionShadow && again.captureCorner == .small && again.captureBackground == .white && again.beautifyPreset == .ocean)
    }
}

struct CaptureOutputStyleTests {
    private func transparentCorner(_ w: Int, _ h: Int) -> CGImage {
        // 模拟带阴影的窗口截图：四周透明，中间不透明
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 10, y: 10, width: w - 20, height: h - 20))
        return ctx.makeImage()!
    }

    /// 单击选的窗口：不再加区域阴影 / 圆角；选了白底就把透明的阴影区垫白
    @Test func windowShotOnlyGetsBackground() {
        let img = transparentCorner(100, 80)
        let style = CaptureStyle(shadow: true, corner: .medium, background: .white)
        let out = ImageStyler.output(img, scale: 2, isWindow: true, style: style)
        #expect(out.width == 100 && out.height == 80)
        #expect(pixel(out, 0, 0) == (255, 255, 255, 255))
        let kept = ImageStyler.output(img, scale: 2, isWindow: true, style: CaptureStyle(shadow: true, corner: .medium, background: .transparent))
        #expect(pixel(kept, 0, 0).a == 0)
    }

    /// 框选区域：按设置加阴影 / 圆角
    @Test func regionShotGetsDecorated() {
        let img = transparentCorner(100, 80)
        let out = ImageStyler.output(img, scale: 2, isWindow: false, style: CaptureStyle(shadow: true, corner: .none, background: .transparent))
        #expect(out.width == 100 + Int(ImageStyler.shadowMargin * 4))
    }
}

@MainActor
struct BeautifyPreviewTests {
    private func img() -> CGImage {
        let ctx = CGContext(data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        return ctx.makeImage()!
    }

    /// 默认用柔和的雾蓝（日落太红）
    @Test func defaultPresetIsMist() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-bp-\(UUID())")!)
        #expect(s.beautifyPreset == .mist)
        #expect(BeautifyPreset.allCases.first == .mist)
    }

    /// 预览里换一个渐变：图跟着变，设置记住这次的选择
    @Test func switchingPresetRerendersAndRemembers() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-bp-\(UUID())")!)
        let m = BeautifyModel(source: img(), scale: 2, settings: s)
        #expect(m.preset == .mist)
        let before = pixel(m.image, 2, 2)
        m.select(.sunset)
        #expect(m.preset == .sunset && s.beautifyPreset == .sunset)
        #expect(pixel(m.image, 2, 2) != before)
    }
}
