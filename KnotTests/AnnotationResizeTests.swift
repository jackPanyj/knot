import Testing
import AppKit
@testable import Knot

/// 选中标注后拖角改大小：方框、椭圆、马赛克拖四个角，箭头、直线拖两头
@MainActor
struct AnnotationResizeTests {
    /// 离屏建一次截图：选区 600×400，画布坐标从 (0, 0) 起
    @MainActor private struct Stage {
        let session: CaptureSession, overlay: OverlayWindow, c: AnnotationController
        func drag(_ a: CGPoint, _ b: CGPoint) { c.mouseDown(at: a); c.mouseDragged(to: b); c.mouseUp(at: b) }
        func click(_ p: CGPoint) { c.mouseDown(at: p); c.mouseUp(at: p) }
        var shapes: [Shape] { c.model.shapes }
    }

    private func stage(_ tool: Tool) -> Stage {
        let ctx = CGContext(data: nil, width: 1000, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, image: ctx.makeImage()!)
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-resize-\(UUID().uuidString)")!)) { _ in }
        s.screens = [screen]
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 700, y: 500))
        s.mouseUp(at: CGPoint(x: 700, y: 500))
        let w = OverlayWindow(session: s, screen: screen)
        let c = AnnotationController(session: s, overlay: w)
        c.tool = tool
        return Stage(session: s, overlay: w, c: c)
    }

    /// 画一个 (50,50)–(150,120) 的，再点一下边选中
    private func selectedBox(_ tool: Tool = .rect) -> Stage {
        let t = stage(tool)
        t.drag(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 120))
        t.click(CGPoint(x: 100, y: 52))
        return t
    }

    @Test(arguments: [Tool.rect, .ellipse, .mosaic])
    func dragCornerResizes(_ tool: Tool) {
        let t = selectedBox(tool)
        t.drag(CGPoint(x: 150, y: 120), CGPoint(x: 200, y: 180))
        #expect(t.shapes.count == 1)
        #expect(t.shapes.first?.bounds == CGRect(x: 50, y: 50, width: 150, height: 130))
        t.c.undo()   // 改一次大小是一步撤销
        #expect(t.shapes.first?.bounds == CGRect(x: 50, y: 50, width: 100, height: 70))
    }

    /// 四个角都能拖，对角不动
    @Test func everyCornerKeepsOppositeFixed() {
        for (corner, to, want) in [(CGPoint(x: 50, y: 120), CGPoint(x: 30, y: 150), CGRect(x: 30, y: 50, width: 120, height: 100)),
                                   (CGPoint(x: 50, y: 50), CGPoint(x: 70, y: 60), CGRect(x: 70, y: 60, width: 80, height: 60)),
                                   (CGPoint(x: 150, y: 50), CGPoint(x: 160, y: 20), CGRect(x: 50, y: 20, width: 110, height: 100))] {
            let t = selectedBox()
            t.drag(corner, to)
            #expect(t.shapes.first?.bounds == want)
        }
    }

    /// 拖过对面的角就翻过去
    @Test func dragPastOppositeCornerFlips() {
        let t = selectedBox()
        t.drag(CGPoint(x: 150, y: 120), CGPoint(x: 20, y: 30))
        #expect(t.shapes.first?.bounds == CGRect(x: 20, y: 30, width: 30, height: 20))
    }

    @Test(arguments: [Tool.arrow, .line])
    func dragEndsOfLine(_ tool: Tool) {
        let t = stage(tool)
        t.drag(CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 10))
        t.click(CGPoint(x: 60, y: 10))
        t.drag(CGPoint(x: 110, y: 10), CGPoint(x: 110, y: 90))
        #expect(t.shapes.first?.points == [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 90)])
        t.drag(CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 40))
        #expect(t.shapes.first?.points == [CGPoint(x: 30, y: 40), CGPoint(x: 110, y: 90)])
        #expect(t.shapes.count == 1)
    }

    /// 按得偏一点也不会跳：角跟着鼠标走同样的距离；拖出选区就停在边上
    @Test func offCenterGrabAndClamp() {
        let t = selectedBox()
        t.drag(CGPoint(x: 153, y: 123), CGPoint(x: 163, y: 133))
        #expect(t.shapes.first?.bounds == CGRect(x: 50, y: 50, width: 110, height: 80))
        t.drag(CGPoint(x: 160, y: 130), CGPoint(x: 9999, y: 9999))
        #expect(t.shapes.first?.bounds == CGRect(x: 50, y: 50, width: 550, height: 350))
    }

    /// 只点一下角、或缩到看不见，都当没改：撤销一步就是撤销画它的那一步
    @Test func clickOrCollapseChangesNothing() {
        let t = selectedBox()
        t.click(CGPoint(x: 150, y: 120))
        t.drag(CGPoint(x: 150, y: 120), CGPoint(x: 51, y: 51))
        #expect(t.shapes.first?.bounds == CGRect(x: 50, y: 50, width: 100, height: 70))
        t.c.undo()
        #expect(t.shapes.isEmpty)
    }

    /// 没点角就还是移动；没选中时按在角上也是移动；很小的框中间照样能拖着走
    @Test func bodyDragStillMoves() {
        let t = selectedBox()
        t.drag(CGPoint(x: 100, y: 85), CGPoint(x: 110, y: 95))
        #expect(t.shapes.first?.bounds == CGRect(x: 60, y: 60, width: 100, height: 70))
        let u = stage(.rect)
        u.drag(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 120))
        u.drag(CGPoint(x: 150, y: 120), CGPoint(x: 160, y: 130))
        #expect(u.shapes.first?.bounds == CGRect(x: 60, y: 60, width: 100, height: 70))
        let v = stage(.rect)
        v.drag(CGPoint(x: 200, y: 200), CGPoint(x: 212, y: 212))
        v.click(CGPoint(x: 206, y: 206))
        v.drag(CGPoint(x: 206, y: 206), CGPoint(x: 226, y: 226))
        #expect(v.shapes.first?.bounds == CGRect(x: 220, y: 220, width: 12, height: 12))
    }

    /// 光标：角上是对应方向的缩放，线的两头是抓手，其他地方不管；没选中时没有
    @Test func cursorOnHandles() {
        let t = selectedBox()
        #expect(t.c.handleCursor(at: CGPoint(x: 150, y: 120)) == .resize(.topRight))
        #expect(t.c.handleCursor(at: CGPoint(x: 50, y: 50)) == .resize(.bottomLeft))
        #expect(t.c.handleCursor(at: CGPoint(x: 100, y: 85)) == nil)
        let a = stage(.arrow)
        a.drag(CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 10))
        #expect(a.c.handleCursor(at: CGPoint(x: 110, y: 10)) == nil)
        a.click(CGPoint(x: 60, y: 10))
        #expect(a.c.handleCursor(at: CGPoint(x: 110, y: 10)) == .move)
    }

    /// 画笔、荧光笔、文字、序号没有拖拽点
    @Test func otherToolsHaveNoHandles() {
        for tool in [Tool.pen, .highlighter, .text, .step] {
            let s = Shape(tool: tool, points: [.zero, CGPoint(x: 50, y: 50)], color: .red, width: .medium, text: "a", stepNumber: 1)
            #expect(s.handles.isEmpty && s.handleIndex(at: .zero) == nil)
        }
    }
}
