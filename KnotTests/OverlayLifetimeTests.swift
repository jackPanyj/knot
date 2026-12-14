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
