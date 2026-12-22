import SwiftUI

/// 纵轴范围：价格这类数波动只占自身一小部分（最小值 ≥ 最大值的一半），从 0 画会变成一条直线，
/// 这时只看数据附近（上下各留 15%）；花费、用量这类从 0 起跳的返回 nil，照旧从 0 画
enum ChartScale {
    static func domain(_ values: [Double]) -> ClosedRange<Double>? {
        // 有负数（盈亏、温度）：从最低画到最高，把 0 也包进来
        if let lo = values.min(), lo < 0 {
            let hi = max(values.max() ?? 0, 0), pad = (hi - lo) * 0.08
            return (lo - pad)...(hi + pad)
        }
        guard let lo = values.min(), let hi = values.max(), lo > 0, lo >= hi * 0.5 else { return nil }
        let pad = max((hi - lo) * 0.15, hi * 0.002)
        return (lo - pad)...(hi + pad)
    }
}

/// 平滑曲线：单调三次插值（Fritsch–Butland），曲线经过每个点，而且不会冲过相邻两点之间的范围
enum SmoothCurve {
    struct Segment: Equatable { var c1: CGPoint; var c2: CGPoint; var to: CGPoint }

    static func segments(_ p: [CGPoint]) -> [Segment] {
        guard p.count >= 2 else { return [] }
        let n = p.count
        var m = [CGFloat](repeating: 0, count: n - 1)   // 每段的斜率
        for i in 0..<(n - 1) {
            let dx = p[i + 1].x - p[i].x
            m[i] = dx == 0 ? 0 : (p[i + 1].y - p[i].y) / dx
        }
        var t = [CGFloat](repeating: 0, count: n)       // 每个点的切线斜率
        t[0] = m[0]
        t[n - 1] = m[n - 2]
        for i in 1..<(n - 1) where m[i - 1] * m[i] > 0 {
            let d0 = p[i].x - p[i - 1].x, d1 = p[i + 1].x - p[i].x
            t[i] = 3 * (d0 + d1) / ((2 * d1 + d0) / m[i - 1] + (d1 + 2 * d0) / m[i])
        }
        return (0..<(n - 1)).map { i in
            let dx = (p[i + 1].x - p[i].x) / 3
            return Segment(c1: CGPoint(x: p[i].x + dx, y: p[i].y + t[i] * dx),
                           c2: CGPoint(x: p[i + 1].x - dx, y: p[i + 1].y - t[i + 1] * dx),
                           to: p[i + 1])
        }
    }

    /// 从第一个点开始的平滑路径；closeTo 给了就往下封口成面积（填渐变用）
    static func path(_ pts: [CGPoint], closeTo bottom: CGFloat? = nil) -> Path {
        Path { path in
            guard let first = pts.first else { return }
            if let bottom {
                path.move(to: CGPoint(x: first.x, y: bottom))
                path.addLine(to: first)
            } else {
                path.move(to: first)
            }
            for s in segments(pts) { path.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
            if let bottom, let last = pts.last {
                path.addLine(to: CGPoint(x: last.x, y: bottom))
                path.closeSubpath()
            }
        }
    }
}
