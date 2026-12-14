import Foundation

enum Formatters {
    /// ≥100 取整加千分位（$1,028），否则两位小数（$99.46）
    static func cost(_ v: Double) -> String {
        if v >= 100 {
            let f = NumberFormatter()
            f.locale = Locale(identifier: "en_US")
            f.numberStyle = .decimal
            f.maximumFractionDigits = 0
            return "$" + (f.string(from: NSNumber(value: v.rounded())) ?? String(Int(v)))
        }
        return String(format: "$%.2f", v)
    }

    /// ≥1 亿：x.x 亿；≥1 万：x 万
    static func tokens(_ n: Int) -> String {
        let v = Double(n)
        if v >= 1e8 { return String(format: String(localized: "%.1f 亿"), v / 1e8) }
        if v >= 1e4 { return String(format: String(localized: "%.0f 万"), v / 1e4) }
        return String(n)
    }

    static func gigabytes(_ bytes: Int64) -> String { "\(Int((Double(bytes) / 1_073_741_824).rounded()))G" }

    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}
