import Testing
import CoreGraphics
@testable import Knot

struct SelectionGeometryTests {
    private func screen(_ frame: CGRect, scale: CGFloat) -> FrozenScreen {
        let w = Int(frame.width * scale), h = Int(frame.height * scale)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return FrozenScreen(displayID: 1, frame: frame, scale: scale, image: ctx.makeImage()!)
    }

    @Test func normalizedHandlesReverseDrag() {
        #expect(SelectionGeometry.normalized(from: CGPoint(x: 100, y: 80), to: CGPoint(x: 40, y: 20)) == CGRect(x: 40, y: 20, width: 60, height: 60))
    }

    @Test func cropRectUsesScreenScale() {
        let external = screen(CGRect(x: 1512, y: 0, width: 1920, height: 1080), scale: 1)
        #expect(SelectionGeometry.cropRect(selection: CGRect(x: 1612, y: 100, width: 200, height: 50), screen: external)
                == CGRect(x: 100, y: 930, width: 200, height: 50))
        let main = screen(CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
        #expect(SelectionGeometry.cropRect(selection: CGRect(x: 10, y: 10, width: 100, height: 100), screen: main)
                == CGRect(x: 20, y: 1744, width: 200, height: 200))
    }

    @Test func cropRectClampsToScreen() {
        let main = screen(CGRect(x: 0, y: 0, width: 100, height: 100), scale: 2)
        #expect(SelectionGeometry.cropRect(selection: CGRect(x: -10, y: 90, width: 30, height: 30), screen: main)
                == CGRect(x: 0, y: 0, width: 40, height: 20))
    }

    @Test func topWindowPicksFrontmost() {
        let front = WindowTarget(windowID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100), title: "front")
        let back = WindowTarget(windowID: 2, frame: CGRect(x: 0, y: 0, width: 300, height: 300), title: "back")
        #expect(SelectionGeometry.topWindow(at: CGPoint(x: 50, y: 50), in: [front, back])?.windowID == 1)
        #expect(SelectionGeometry.topWindow(at: CGPoint(x: 200, y: 200), in: [front, back])?.windowID == 2)
        #expect(SelectionGeometry.topWindow(at: CGPoint(x: 500, y: 500), in: [front, back]) == nil)
    }

    @Test func resizeFromCornerNeverInvertsBelowMinimum() {
        let r = CGRect(x: 0, y: 0, width: 100, height: 100)
        // 右下角（AppKit 坐标：maxX, minY）拖到左上外面
        #expect(SelectionGeometry.resize(r, handle: .bottomRight, to: CGPoint(x: -50, y: 200)) == CGRect(x: 0, y: 96, width: 4, height: 4))
        #expect(SelectionGeometry.resize(r, handle: .topLeft, to: CGPoint(x: 30, y: 60)) == CGRect(x: 30, y: 0, width: 70, height: 60))
        #expect(SelectionGeometry.resize(r, handle: .right, to: CGPoint(x: 150, y: 999)) == CGRect(x: 0, y: 0, width: 150, height: 100))
    }

    @Test func handleHitTest() {
        let r = CGRect(x: 100, y: 100, width: 200, height: 100)
        #expect(SelectionGeometry.handle(at: CGPoint(x: 101, y: 199), in: r) == .topLeft)
        #expect(SelectionGeometry.handle(at: CGPoint(x: 200, y: 101), in: r) == .bottom)
        #expect(SelectionGeometry.handle(at: CGPoint(x: 200, y: 150), in: r) == nil)
    }
}

struct WindowRecaptureTests {
    let front = WindowTarget(windowID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100), title: nil)
    let back = WindowTarget(windowID: 2, frame: CGRect(x: 50, y: 50, width: 200, height: 200), title: nil)
    let apart = WindowTarget(windowID: 3, frame: CGRect(x: 400, y: 400, width: 100, height: 100), title: nil)

    /// 没被挡住、不要阴影：直接用冻结的屏幕画面（单独截会把毛玻璃截成灰色）
    @Test func recaptureOnlyWhenOccludedOrShadow() {
        let list = [front, back, apart]
        #expect(!SelectionGeometry.needsSeparateCapture(front, in: list, shadow: false))
        #expect(SelectionGeometry.needsSeparateCapture(back, in: list, shadow: false))
        #expect(!SelectionGeometry.needsSeparateCapture(apart, in: list, shadow: false))
        #expect(SelectionGeometry.needsSeparateCapture(front, in: list, shadow: true))
    }
}
