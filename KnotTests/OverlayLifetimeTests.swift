import Testing
import AppKit
@testable import Knot

@MainActor
struct OverlayLifetimeTests {
    /// 录屏选完区域后截图会话立刻结束释放，系统还会再画一次遮罩：这时不能崩（之前 unowned 直接 abort）
    @Test func drawAfterSessionReleasedDoesNotCrash() {
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1, image: ctx.makeImage()!)
        let defaults = UserDefaults(suiteName: "knot-overlay-\(UUID().uuidString)")!
        var session: CaptureSession? = CaptureSession(mode: .record, settings: AppSettings(defaults: defaults), onFinish: { _ in })
        let view = OverlayView(session: session!, screen: screen)
        view.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        session = nil
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        #expect(rep.pixelsWide > 0)
    }
}

@MainActor
struct CaptureMemoryTests {
    private func image(_ w: Int, _ h: Int) -> CGImage {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    /// 截出来的图只装选区那么大：不能还挂着整块屏的定格画面（钉图、录屏重录会一直留着它）
    @Test func resultDoesNotKeepWholeScreen() {
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, image: image(1000, 800))
        var got: CaptureResult?
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-mem-\(UUID().uuidString)")!)) { got = $0 }
        s.screens = [screen]
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 300, y: 250))
        s.mouseUp(at: CGPoint(x: 300, y: 250))
        s.complete()
        let r = try! #require(got)
        #expect(r.image.width == 200)
        #expect(r.image.bytesPerRow < 1000 * 4)
        #expect(r.screen.frame == screen.frame)
        #expect(r.screen.displayID == 1)
    }

    /// 录屏只留位置，不留截图
    @Test func recordResultKeepsNoScreenshot() {
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, image: image(1000, 800))
        var got: CaptureResult?
        let s = CaptureSession(mode: .record, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-mem-\(UUID().uuidString)")!)) { got = $0 }
        s.screens = [screen]
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 600, y: 500))
        s.mouseUp(at: CGPoint(x: 600, y: 500))
        let r = try! #require(got)
        #expect(r.image.width == 1)
        #expect(r.selection.width == 500)
    }

    /// 遮罩关掉后放掉定格画面：关掉的窗口可能还被系统引用着
    @Test func closedOverlayDropsFrozenImage() {
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1, image: image(100, 100))
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-mem-\(UUID().uuidString)")!)) { _ in }
        let w = OverlayWindow(session: s, screen: screen)
        #expect(w.contentView?.layer?.contents != nil)
        w.releaseFrozenImage()
        #expect(w.contentView == nil)
    }

    /// 系统还拿着遮罩上的视图时：它那份整屏画面要放掉，它也要离开窗口（否则两块整屏大小的绘制缓冲一直留着，
    /// 实测每截一次图多留约 45 MB）
    @Test func closedOverlayViewDropsImageAndLeavesWindow() throws {
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1, image: image(100, 100))
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-mem-\(UUID().uuidString)")!)) { _ in }
        let w = OverlayWindow(session: s, screen: screen)
        let view = try #require(w.chrome)   // 模拟被系统引用着
        #expect(view.frozenImage != nil)
        w.releaseFrozenImage()
        #expect(view.frozenImage == nil)
        #expect(view.superview == nil)
        #expect(view.window == nil)
    }

    /// 截完以后会话里不再留着选区所在屏（它带着整屏画面）
    @Test func finishedSessionDropsSelectionScreen() {
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, image: image(1000, 800))
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-mem-\(UUID().uuidString)")!)) { _ in }
        s.screens = [screen]
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 300, y: 250))
        s.mouseUp(at: CGPoint(x: 300, y: 250))
        #expect(s.selectionScreen != nil)
        s.complete()
        #expect(s.selectionScreen == nil)
    }
}

/// 遮罩不再整屏自绘：蒙层、选框是形状图层，放大镜和尺寸标签是小图，整屏不留绘制缓冲
@MainActor
struct OverlayLayersTests {
    private func image(_ w: Int, _ h: Int) -> CGImage {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    private func make() -> (CaptureSession, OverlayView) {
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 2, image: image(2000, 1600))
        let s = CaptureSession(mode: .annotate, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-layers-\(UUID().uuidString)")!)) { _ in }
        s.screens = [screen]
        let v = OverlayView(session: s, screen: screen)
        v.frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        return (s, v)
    }

    @Test func noFullScreenBacking() {
        let (s, v) = make()
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 300, y: 250))
        s.mouseUp(at: CGPoint(x: 300, y: 250))
        v.refreshLayers()
        #expect(v.wantsUpdateLayer)
        #expect(v.layer?.contents == nil)
        // 带图片内容的子图层都很小（尺寸标签、放大镜）
        let withContents = (v.layer?.sublayers ?? []).filter { $0.contents != nil && !$0.isHidden }
        #expect(!withContents.isEmpty)
        for l in withContents { #expect(l.frame.width * l.frame.height < 300 * 300) }
    }

    @Test func dimHasHoleAtSelection() throws {
        let (s, v) = make()
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 300, y: 250))
        s.mouseUp(at: CGPoint(x: 300, y: 250))
        v.refreshLayers()
        let dim = try #require(v.dimLayer.path)
        #expect(v.dimLayer.fillRule == .evenOdd)
        #expect(dim.boundingBox == CGRect(x: 0, y: 0, width: 1000, height: 800))
        #expect(!dim.contains(CGPoint(x: 200, y: 200), using: .evenOdd))   // 选区里挖空
        #expect(dim.contains(CGPoint(x: 500, y: 500), using: .evenOdd))
        let border = try #require(v.selectionLayer.path)
        #expect(abs(border.boundingBox.width - 201) < 0.01)
        #expect(!v.sizeLabelLayer.isHidden)
    }

    /// 没选区时：蒙层整块，不显示选框和尺寸
    @Test func idleShowsNoSelection() throws {
        let (s, v) = make()
        v.refreshLayers()
        defer { withExtendedLifetime(s) {} }   // 遮罩对会话是弱引用
        let dim = try #require(v.dimLayer.path)
        #expect(dim.contains(CGPoint(x: 200, y: 200), using: .evenOdd))
        #expect(v.selectionLayer.isHidden)
        #expect(v.sizeLabelLayer.isHidden)
    }
}
