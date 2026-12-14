import Testing
import AppKit
@testable import Knot

struct ClipboardPinParseTests {
    @Test func parsesColors() {
        #expect(ClipboardPin.color(from: "#FF6A3D") == RGBA(hex: 0xFF6A3D))
        #expect(ClipboardPin.color(from: "  #ff6a3d \n") == RGBA(hex: 0xFF6A3D))
        #expect(ClipboardPin.color(from: "#f6a") == RGBA(hex: 0xFF66AA))
        #expect(ClipboardPin.color(from: "rgb(255, 106, 61)") == RGBA(hex: 0xFF6A3D))
        let a = ClipboardPin.color(from: "#FF6A3D80")
        #expect(a != nil && abs(a!.a - 128.0 / 255) < 0.01)
        #expect(ClipboardPin.color(from: "hello") == nil)
        #expect(ClipboardPin.color(from: "#GG0000") == nil)
        #expect(ClipboardPin.color(from: "#FF6A3D is orange") == nil)
    }

    private func png() -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }

    /// 图片优先；纯颜色值 → 色块；其他文字 → 文字卡；什么都没有 → nil
    @Test func picksContent() {
        func snap(string: String? = nil, png: Data? = nil) -> PasteboardSnapshot {
            PasteboardSnapshot(types: [], string: string, rtf: nil, png: png, fileURLs: [], sourceBundleID: nil)
        }
        if case .image = ClipboardPin.content(of: snap(string: "x", png: png())) {} else { Issue.record("应为图片") }
        #expect(ClipboardPin.content(of: snap(string: "#123456")) == .color(RGBA(hex: 0x123456), "#123456"))
        #expect(ClipboardPin.content(of: snap(string: "let a = 1")) == .text("let a = 1"))
        #expect(ClipboardPin.content(of: snap(string: "   ")) == nil)
        #expect(ClipboardPin.content(of: snap()) == nil)
    }

    @Test func rendersTextCard() {
        let img = ClipboardPin.renderText("第一行\n第二行 The quick brown fox", scale: 2)
        #expect(img.width > 100 && img.width <= Int(ClipboardPin.maxTextWidth * 2) + 1)
        #expect(img.height > 40)
        let long = ClipboardPin.renderText(String(repeating: "很长的一段文字。", count: 2000), scale: 2)
        #expect(long.height <= Int(ClipboardPin.maxTextHeight * 2) + 1)
    }

    @Test func rendersColorSwatch() {
        let img = ClipboardPin.renderColor(RGBA(hex: 0xFF6A3D), label: "#FF6A3D", scale: 2)
        #expect(img.width > 100 && img.height > 100)
    }
}

@MainActor
struct PinEnhancementTests {
    private func image(_ w: Int = 40, _ h: Int = 30) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
        return ctx.makeImage()!
    }

    @Test func rotateAndFlip() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        let w = PinWindow.last!
        w.rotate(clockwise: true)
        #expect(w.frame.size == CGSize(width: 30, height: 40))
        #expect(w.currentImage.width == 30 && w.currentImage.height == 40)
        w.rotate(clockwise: false)
        #expect(w.frame.size == CGSize(width: 40, height: 30))
        w.flip(horizontal: true)
        #expect(w.frame.size == CGSize(width: 40, height: 30))
        PinWindow.closeAll()
    }

    /// 鼠标穿透：点击穿到下面的窗口，同时变半透明；取消后恢复
    @Test func passthrough() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        let w = PinWindow.last!
        w.setPassthrough(true)
        #expect(w.ignoresMouseEvents && w.alphaValue < 1)
        PinWindow.clearPassthroughAll()
        #expect(!w.ignoresMouseEvents && w.alphaValue == 1)
        PinWindow.closeAll()
    }

    /// 一键隐藏 / 显示全部钉图；重新显示时顺便取消穿透（穿透后点不到它，这是找回来的办法）
    @Test func hideShowAll() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        PinWindow.last!.setPassthrough(true)
        PinWindow.toggleAll()
        #expect(PinWindow.visibleCount == 0 && PinWindow.openCount == 2)
        PinWindow.toggleAll()
        #expect(PinWindow.visibleCount == 2)
        #expect(!PinWindow.last!.ignoresMouseEvents)
        PinWindow.closeAll()
    }

    @Test func newHotkeyDefaults() {
        #expect(AppSettings.defaultHotkeys[.pinClipboard]?.display == "⌃⌘V")
        #expect(AppSettings.defaultHotkeys[.togglePins]?.display == "⌃⌘H")
    }
}
