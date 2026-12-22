import Testing
import CoreGraphics
@testable import Knot

struct ScrollCaptureGeometryTests {
    /// AppKit 全局坐标（左下原点）→ 显示器内的左上原点坐标
    @Test func sourceRectFlipsY() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(ScrollCapture.sourceRect(selection: CGRect(x: 100, y: 200, width: 300, height: 400), displayFrame: display)
                == CGRect(x: 100, y: 382, width: 300, height: 400))
        let second = CGRect(x: 1512, y: -100, width: 1920, height: 1080)
        #expect(ScrollCapture.sourceRect(selection: CGRect(x: 1612, y: 0, width: 200, height: 100), displayFrame: second)
                == CGRect(x: 100, y: 880, width: 200, height: 100))
    }

    /// 预览放在选区右边；右边放不下放左边；都放不下贴着屏幕右边放在选区里
    @Test func previewPlacement() {
        let vf = CGRect(x: 0, y: 0, width: 1500, height: 900)
        let right = ScrollCapture.previewFrame(selection: CGRect(x: 200, y: 100, width: 600, height: 500), visible: vf)
        #expect(right.minX == 812 && right.width == ScrollCapture.previewWidth && right.maxY == 600)
        let left = ScrollCapture.previewFrame(selection: CGRect(x: 600, y: 100, width: 850, height: 500), visible: vf)
        #expect(left.maxX == 588)
        let inside = ScrollCapture.previewFrame(selection: CGRect(x: 20, y: 0, width: 1460, height: 900), visible: vf)
        #expect(inside.maxX <= vf.maxX - 8 && inside.minY >= vf.minY)
    }
}

struct AutoScrollStopTests {
    /// 连续 3 次没动 = 滚到底了；中间接上过就重新数
    @Test func stopsAtBottom() {
        var a = AutoScrollPolicy(maxHeight: 30000)
        #expect(a.record(.unchanged, height: 1000) == .keepGoing)
        #expect(a.record(.unchanged, height: 1000) == .keepGoing)
        #expect(a.record(.appended(300), height: 1300) == .keepGoing)
        #expect(a.record(.unchanged, height: 1300) == .keepGoing)
        #expect(a.record(.unchanged, height: 1300) == .keepGoing)
        #expect(a.record(.unchanged, height: 1300) == .reachedEnd)
    }

    @Test func stopsAtMaxHeight() {
        var a = AutoScrollPolicy(maxHeight: 2000)
        #expect(a.record(.appended(900), height: 1900) == .keepGoing)
        #expect(a.record(.appended(300), height: 2200) == .tooLong)
    }

    /// 一直对不上（页面在变 / 滚太快）也停，别无限滚下去
    @Test func stopsWhenLostRepeatedly() {
        var a = AutoScrollPolicy(maxHeight: 30000)
        for _ in 0..<5 { #expect(a.record(.lost, height: 500) == .keepGoing) }
        #expect(a.record(.lost, height: 500) == .lost)
    }
}

struct StitcherPreviewTests {
    @Test func scaledPreviewKeepsAspect() {
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let s = ScrollStitcher(first: ctx.makeImage()!)
        let p = s.makeImage(width: 100)!
        #expect(p.width == 100 && p.height == 75)
    }
}

/// 长截图的启动和结束（不碰屏幕：画面是合成的）
@MainActor
struct ScrollCaptureLifecycleTests {
    private let screen = ScreenGeometry(displayID: 1, frame: CGRect(x: 0, y: 0, width: 800, height: 600), scale: 1)
    private let selection = CGRect(x: 0, y: 0, width: 100, height: 100)

    nonisolated private static func blank() -> CGImage {
        CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    /// 刚开始就按 Esc：还没起来的截图循环不能再起来（之前会在后台一直截到退出 Knot）
    @Test func cancelDuringSetupNeverStartsLoop() async throws {
        var done = 0, grabs = 0
        let c = ScrollCaptureController(selection: selection, screen: screen, makeGrabber: {
            try await Task.sleep(for: .milliseconds(50))
            return { grabs += 1; return Self.blank() }
        }, onDone: { _ in done += 1 })
        let begin = Task { await c.begin() }
        try await Task.sleep(for: .milliseconds(10))
        c.cancel()
        await begin.value
        try await Task.sleep(for: .milliseconds(300))
        c.loop?.cancel()
        #expect(c.loop == nil)
        #expect(grabs == 0)
        #expect(done == 1)
    }

    @Test func finishDeliversImageOnce() async throws {
        var images: [CGImage?] = []
        let c = ScrollCaptureController(selection: selection, screen: screen, makeGrabber: { { Self.blank() } }, onDone: { images.append($0) })
        await c.begin()
        c.finish()
        c.cancel()
        for _ in 0..<100 where images.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        c.loop?.cancel()
        #expect(images.count == 1 && images.first??.width == 100)
    }
}
