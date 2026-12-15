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
}
