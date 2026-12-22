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
    static func tokens(_ n: Int, chinese: Bool = usesChinese) -> String {
        guard chinese else { return western(n) }
        let v = Double(n)
        if v >= 1e8 { return String(format: "%.1f 亿", v / 1e8) }
        if v >= 1e4 { return String(format: "%.0f 万", v / 1e4) }
        return String(n)
    }

    /// 界面是不是中文：大数字用万、亿，还是 K、M、B（一亿不是一个 B，不能直接换单位翻译）
    static var usesChinese: Bool { (Bundle.main.preferredLocalizations.first ?? "zh").hasPrefix("zh") }

    /// 12.3K、230M、7.5B
    static func western(_ n: Int) -> String {
        for (unit, suffix) in [(1e9, "B"), (1e6, "M"), (1e3, "K")] where Double(n) >= unit {
            var s = String(format: Double(n) / unit >= 100 ? "%.0f" : "%.1f", Double(n) / unit)
            if s.hasSuffix(".0") { s.removeLast(2) }
            return s + suffix
        }
        return String(n)
    }

    static func gigabytes(_ bytes: Int64) -> String { "\(Int((Double(bytes) / 1_073_741_824).rounded()))G" }

    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}
