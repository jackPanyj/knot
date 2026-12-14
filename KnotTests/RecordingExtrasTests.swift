import Testing
import AVFoundation
@testable import Knot

struct PauseClockTests {
    func t(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    /// 暂停期间的画面丢掉；继续之后的时间往前挪，把暂停那段扣掉
    @Test func mapsTimesAroundPauses() {
        var c = PauseClock()
        #expect(c.map(t(1))?.seconds == 1)
        c.pause(at: t(2))
        #expect(c.isPaused)
        #expect(c.map(t(3)) == nil)
        c.resume(at: t(5))
        #expect(!c.isPaused)
        #expect(c.map(t(6))?.seconds == 3)          // 6 - 3 秒暂停
        c.pause(at: t(7)); c.resume(at: t(8))
        #expect(c.map(t(9))?.seconds == 5)          // 再扣 1 秒
        #expect(c.map(t(4.5)) == nil)               // 落在暂停区间里的迟到帧也丢
    }

    /// 计时不算暂停的时间
    @Test func elapsedExcludesPauses() {
        var c = PauseClock()
        let start = t(100)
        c.pause(at: t(104)); c.resume(at: t(110))
        #expect(c.elapsed(since: start, now: t(112)).seconds == 6)
        c.pause(at: t(115))
        #expect(c.elapsed(since: start, now: t(130)).seconds == 9)   // 暂停中停在暂停那一刻
    }

    /// 停止时如果正暂停着：最后一帧补到暂停那一刻
    @Test func endWhilePaused() {
        var c = PauseClock()
        c.pause(at: t(4)); c.resume(at: t(6)); c.pause(at: t(9))
        #expect(c.mapEnd(t(20)).seconds == 7)
        var d = PauseClock()
        d.pause(at: t(2)); d.resume(at: t(3))
        #expect(d.mapEnd(t(10)).seconds == 9)
    }
}

struct RecordScaleTests {
    @Test func downscaleToOneX() {
        #expect(RecordGeometry.outputScale(screen: 2, downscale: true) == 1)
        #expect(RecordGeometry.outputScale(screen: 2, downscale: false) == 2)
        #expect(RecordGeometry.outputScale(screen: 1, downscale: true) == 1)
    }

    @MainActor @Test func settingDefaults() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-rec-\(UUID().uuidString)")!)
        #expect(s.recordDownscale == true)
        #expect(s.recordWebcam == false)
    }
}

struct WebcamBubblePlacementTests {
    /// 放在录制区域里面的右下角（在区域里才录得进去），直径约为短边的 28%，限制在 96~180
    @Test func insideBottomRight() {
        let sel = CGRect(x: 100, y: 100, width: 1000, height: 600)
        let f = WebcamBubble.frame(in: sel)
        #expect(f == CGRect(x: 1100 - 16 - 168, y: 100 + 16, width: 168, height: 168))
        let big = WebcamBubble.frame(in: CGRect(x: 0, y: 0, width: 3000, height: 2000))
        #expect(big?.width == 180)
    }

    /// 区域太小放不下就不显示
    @Test func tooSmallRegion() {
        #expect(WebcamBubble.frame(in: CGRect(x: 0, y: 0, width: 300, height: 110)) == nil)
    }
}
