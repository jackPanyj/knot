import Testing
import AppKit
@testable import Knot

@MainActor
struct PinTests {
    private func image() -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        return ctx.makeImage()!
    }

    @Test func commandPPins() {
        #expect(AnnotationController.commandShortcut("p", shift: false) == .pin)
        #expect(AnnotationController.commandShortcut("c", shift: false) == .copy)
        #expect(AnnotationController.commandShortcut("s", shift: false) == .save)
        #expect(AnnotationController.commandShortcut("x", shift: false) == nil)
    }

    @Test func closeAllPins() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        #expect(PinWindow.openCount == 2)
        PinWindow.closeAll()
        #expect(PinWindow.openCount == 0)
    }

    @Test func rightClickMenu() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        let titles = PinWindow.last?.contextMenu().items.filter { !$0.isSeparatorItem }.map(\.title) ?? []
        #expect(titles == ["复制", "保存", "原始大小", "半透明", "鼠标穿透", "向左旋转", "向右旋转", "水平翻转", "垂直翻转", "关闭", "关闭全部钉图"])
        PinWindow.closeAll()
    }

    /// 鼠标移上去才出现 ×，点它关闭
    @Test func hoverCloseButton() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        let w = PinWindow.last!
        #expect(w.closeButton.isHidden)
        w.setHovering(true)
        #expect(!w.closeButton.isHidden)
        w.setHovering(false)
        #expect(w.closeButton.isHidden)
        w.closeButton.performClick(nil)
        #expect(PinWindow.openCount == 0)
    }

    @Test func translucentToggle() {
        PinWindow.closeAll()
        PinWindow.pin(image(), scale: 1, at: CGRect(x: -5000, y: -5000, width: 40, height: 30))
        let w = PinWindow.last!
        w.toggleTranslucent()
        #expect(w.alphaValue < 1)
        w.toggleTranslucent()
        #expect(w.alphaValue == 1)
        PinWindow.closeAll()
    }
}
