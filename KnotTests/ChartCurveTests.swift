import Testing
import CoreGraphics
@testable import Knot

struct ChartScaleTests {
    /// 价格这类数（350～358）从 0 画就是一条直线：自动只看数据附近
    @Test func zoomsWhenRangeIsNarrow() throws {
        let d = try #require(ChartScale.domain([350, 352, 358]))
        #expect(d.lowerBound > 340 && d.lowerBound < 350)
        #expect(d.upperBound > 358 && d.upperBound < 368)
    }

    /// 花费、用量这类从 0 起跳的，还是从 0 画
    @Test func keepsZeroWhenRangeIsWide() {
        #expect(ChartScale.domain([0, 5, 12]) == nil)
        #expect(ChartScale.domain([3, 10]) == nil)
        #expect(ChartScale.domain([]) == nil)
    }

    @Test func flatSeriesStillHasHeight() throws {
        let d = try #require(ChartScale.domain([100, 100, 100]))
        #expect(d.lowerBound < 100 && d.upperBound > 100)
    }
}

struct SmoothCurveTests {
    /// 平滑曲线不能冲过相邻两点（单调三次插值）：平的地方控制点也是平的
    @Test func controlPointsStayWithinSegment() {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 20, y: 10), CGPoint(x: 30, y: 10), CGPoint(x: 40, y: 3)]
        let segs = SmoothCurve.segments(pts)
        #expect(segs.count == 4)
        for (i, s) in segs.enumerated() {
            let lo = min(pts[i].y, pts[i + 1].y), hi = max(pts[i].y, pts[i + 1].y)
            for c in [s.c1, s.c2] { #expect(c.y >= lo - 1e-9 && c.y <= hi + 1e-9) }
            #expect(s.to == pts[i + 1])
        }
        #expect(segs[0].c1.y == 0 && segs[0].c2.y == 0)
    }
}
