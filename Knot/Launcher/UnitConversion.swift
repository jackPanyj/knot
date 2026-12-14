import Foundation

/// 单位换算：`10 km`、`30°C`、`5 斤`、`10 km to mi`、`10 公里换成英里`。没写目标单位时公制和英制互换，中文单位换成公制
struct UnitResult: Equatable {
    var amountText: String
    var fromSymbol: String
    var toSymbol: String
    var resultText: String
    /// 复制用：不带千分位
    var copyText: String
    var category: String
}

enum UnitConversion {
    private struct Unit {
        let symbol: String
        let category: Category
        /// 换成基准单位：基准 = 值 × factor + offset（温度用到 offset）
        let factor: Double
        var offset: Double = 0
        let aliases: [String]
        /// 没写目标时换成什么
        let fallback: String
    }

    private enum Category {
        case length, mass, temperature, area, volume, speed, data
        var title: String {
            switch self {
            case .length: String(localized: "长度")
            case .mass: String(localized: "重量")
            case .temperature: String(localized: "温度")
            case .area: String(localized: "面积")
            case .volume: String(localized: "体积")
            case .speed: String(localized: "速度")
            case .data: String(localized: "数据大小")
            }
        }
    }

    private static let units: [Unit] = [
        // 长度（基准：米）
        Unit(symbol: "mm", category: .length, factor: 0.001, aliases: ["mm", "毫米"], fallback: "in"),
        Unit(symbol: "cm", category: .length, factor: 0.01, aliases: ["cm", "厘米"], fallback: "in"),
        Unit(symbol: "m", category: .length, factor: 1, aliases: ["m", "米", "meter", "meters", "metre", "metres"], fallback: "ft"),
        Unit(symbol: "km", category: .length, factor: 1000, aliases: ["km", "公里", "千米", "kilometer", "kilometers", "kilometre", "kilometres"], fallback: "mi"),
        Unit(symbol: "in", category: .length, factor: 0.0254, aliases: ["in", "inch", "inches", "英寸"], fallback: "cm"),
        Unit(symbol: "ft", category: .length, factor: 0.3048, aliases: ["ft", "foot", "feet", "英尺"], fallback: "m"),
        Unit(symbol: "yd", category: .length, factor: 0.9144, aliases: ["yd", "yard", "yards", "码"], fallback: "m"),
        Unit(symbol: "mi", category: .length, factor: 1609.344, aliases: ["mi", "mile", "miles", "英里"], fallback: "km"),
        Unit(symbol: "nmi", category: .length, factor: 1852, aliases: ["nmi", "海里"], fallback: "km"),
        Unit(symbol: "尺", category: .length, factor: 1.0 / 3, aliases: ["尺", "市尺"], fallback: "cm"),
        Unit(symbol: "寸", category: .length, factor: 1.0 / 30, aliases: ["寸", "市寸"], fallback: "cm"),
        Unit(symbol: "里", category: .length, factor: 500, aliases: ["里", "市里"], fallback: "km"),
        // 重量（基准：千克）
        Unit(symbol: "mg", category: .mass, factor: 1e-6, aliases: ["mg", "毫克"], fallback: "g"),
        Unit(symbol: "g", category: .mass, factor: 0.001, aliases: ["g", "克", "gram", "grams"], fallback: "oz"),
        Unit(symbol: "kg", category: .mass, factor: 1, aliases: ["kg", "公斤", "千克", "kilogram", "kilograms", "kilo", "kilos"], fallback: "lb"),
        Unit(symbol: "t", category: .mass, factor: 1000, aliases: ["t", "吨", "ton", "tons", "tonne", "tonnes"], fallback: "lb"),
        Unit(symbol: "lb", category: .mass, factor: 0.45359237, aliases: ["lb", "lbs", "pound", "pounds", "磅"], fallback: "kg"),
        Unit(symbol: "oz", category: .mass, factor: 0.028349523125, aliases: ["oz", "ounce", "ounces", "盎司"], fallback: "g"),
        Unit(symbol: "斤", category: .mass, factor: 0.5, aliases: ["斤", "市斤"], fallback: "kg"),
        Unit(symbol: "两", category: .mass, factor: 0.05, aliases: ["两"], fallback: "g"),
        // 温度（基准：开尔文）
        Unit(symbol: "°C", category: .temperature, factor: 1, offset: 273.15, aliases: ["c", "°c", "℃", "摄氏度", "celsius"], fallback: "°F"),
        Unit(symbol: "°F", category: .temperature, factor: 5.0 / 9, offset: 273.15 - 32 * 5.0 / 9, aliases: ["f", "°f", "℉", "华氏度", "fahrenheit"], fallback: "°C"),
        Unit(symbol: "K", category: .temperature, factor: 1, aliases: ["k", "kelvin", "开尔文"], fallback: "°C"),
        // 面积（基准：平方米）
        Unit(symbol: "cm²", category: .area, factor: 1e-4, aliases: ["cm2", "cm²", "平方厘米"], fallback: "in²"),
        Unit(symbol: "m²", category: .area, factor: 1, aliases: ["m2", "m²", "sqm", "平方米", "平米"], fallback: "ft²"),
        Unit(symbol: "km²", category: .area, factor: 1e6, aliases: ["km2", "km²", "平方公里", "平方千米"], fallback: "mi²"),
        Unit(symbol: "in²", category: .area, factor: 0.00064516, aliases: ["in2", "in²", "平方英寸"], fallback: "cm²"),
        Unit(symbol: "ft²", category: .area, factor: 0.09290304, aliases: ["ft2", "ft²", "sqft", "平方英尺"], fallback: "m²"),
        Unit(symbol: "mi²", category: .area, factor: 2_589_988.110336, aliases: ["mi2", "mi²", "平方英里"], fallback: "km²"),
        Unit(symbol: "acre", category: .area, factor: 4046.8564224, aliases: ["acre", "acres", "英亩"], fallback: "m²"),
        Unit(symbol: "ha", category: .area, factor: 10_000, aliases: ["ha", "hectare", "hectares", "公顷"], fallback: "acre"),
        Unit(symbol: "亩", category: .area, factor: 2000.0 / 3, aliases: ["亩"], fallback: "m²"),
        // 体积（基准：立方米）
        Unit(symbol: "ml", category: .volume, factor: 1e-6, aliases: ["ml", "毫升"], fallback: "fl oz"),
        Unit(symbol: "l", category: .volume, factor: 0.001, aliases: ["l", "升", "liter", "liters", "litre", "litres"], fallback: "gal"),
        Unit(symbol: "m³", category: .volume, factor: 1, aliases: ["m3", "m³", "立方米"], fallback: "l"),
        Unit(symbol: "gal", category: .volume, factor: 0.003785411784, aliases: ["gal", "gallon", "gallons", "加仑"], fallback: "l"),
        Unit(symbol: "fl oz", category: .volume, factor: 2.95735295625e-5, aliases: ["floz", "液量盎司"], fallback: "ml"),
        Unit(symbol: "cup", category: .volume, factor: 2.365882365e-4, aliases: ["cup", "cups"], fallback: "ml"),
        // 速度（基准：米每秒）
        Unit(symbol: "km/h", category: .speed, factor: 1 / 3.6, aliases: ["km/h", "kmh", "kph", "公里每小时", "公里/小时", "千米每小时"], fallback: "mph"),
        Unit(symbol: "mph", category: .speed, factor: 0.44704, aliases: ["mph", "英里每小时"], fallback: "km/h"),
        Unit(symbol: "m/s", category: .speed, factor: 1, aliases: ["m/s", "米每秒"], fallback: "km/h"),
        Unit(symbol: "kn", category: .speed, factor: 1852.0 / 3600, aliases: ["kn", "knot", "knots", "节"], fallback: "km/h"),
        // 数据大小（基准：字节）；KB/MB/GB 按 1000（和 macOS 一致），KiB/MiB/GiB 按 1024
        Unit(symbol: "B", category: .data, factor: 1, aliases: ["b", "byte", "bytes", "字节"], fallback: "KB"),
        Unit(symbol: "KB", category: .data, factor: 1e3, aliases: ["kb"], fallback: "KiB"),
        Unit(symbol: "MB", category: .data, factor: 1e6, aliases: ["mb"], fallback: "MiB"),
        Unit(symbol: "GB", category: .data, factor: 1e9, aliases: ["gb"], fallback: "GiB"),
        Unit(symbol: "TB", category: .data, factor: 1e12, aliases: ["tb"], fallback: "TiB"),
        Unit(symbol: "KiB", category: .data, factor: 1024, aliases: ["kib"], fallback: "KB"),
        Unit(symbol: "MiB", category: .data, factor: 1_048_576, aliases: ["mib"], fallback: "MB"),
        Unit(symbol: "GiB", category: .data, factor: 1_073_741_824, aliases: ["gib"], fallback: "GB"),
        Unit(symbol: "TiB", category: .data, factor: 1_099_511_627_776, aliases: ["tib"], fallback: "TB"),
    ]

    private static let byAlias: [String: Unit] = {
        var d: [String: Unit] = [:]
        for u in units { for a in u.aliases { d[a] = u } }
        return d
    }()
    private static let bySymbol = Dictionary(uniqueKeysWithValues: units.map { ($0.symbol, $0) })

    private static func unit(_ raw: String) -> Unit? {
        byAlias[raw.lowercased().replacingOccurrences(of: " ", with: "")]
    }

    private static let chineseKeywords = ["换算成", "转换成", "换成", "转成", "等于多少", "是多少", "等于", "转", "是"]
    private static let englishKeyword = try! NSRegularExpression(pattern: #"\s+(?:to|in|into|as)\s+"#, options: [.caseInsensitive])

    static func convert(_ query: String) -> UnitResult? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard let m = try? NSRegularExpression(pattern: #"^(-?[\d,]*\.?\d+)\s*(.+)$"#).firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
              let numRange = Range(m.range(at: 1), in: q), let restRange = Range(m.range(at: 2), in: q),
              let amount = Double(q[numRange].replacingOccurrences(of: ",", with: "")) else { return nil }
        var rest = String(q[restRange]).trimmingCharacters(in: .whitespaces)

        // 拆成「原单位」和「目标单位」
        var targetRaw: String?
        for sep in ["->", "→", "="] where rest.contains(sep) {
            let parts = rest.components(separatedBy: sep)
            rest = parts[0]; targetRaw = parts.dropFirst().joined(separator: sep)
            break
        }
        if targetRaw == nil, let k = englishKeyword.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
           let r = Range(k.range, in: rest) {
            targetRaw = String(rest[r.upperBound...]); rest = String(rest[..<r.lowerBound])
        }
        if targetRaw == nil {
            for k in chineseKeywords {
                guard let r = rest.range(of: k), unit(String(rest[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)) != nil else { continue }
                targetRaw = String(rest[r.upperBound...]); rest = String(rest[..<r.lowerBound])
                break
            }
        }

        guard let from = unit(rest.trimmingCharacters(in: .whitespaces)) else { return nil }
        let to: Unit
        if let t = targetRaw?.trimmingCharacters(in: .whitespaces), !t.isEmpty {
            guard let u = unit(t), u.category == from.category else { return nil }
            to = u
        } else {
            guard let u = bySymbol[from.fallback] else { return nil }
            to = u
        }
        let base = amount * from.factor + from.offset
        let value = (base - to.offset) / to.factor
        return UnitResult(amountText: Calculator.format(amount), fromSymbol: from.symbol, toSymbol: to.symbol,
                          resultText: format(value, grouping: true), copyText: format(value, grouping: false), category: from.category.title)
    }

    private static func format(_ v: Double, grouping: Bool) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = abs(v) < 0.01 && v != 0 ? 8 : 4
        f.usesGroupingSeparator = grouping
        let s = f.string(from: NSNumber(value: v)) ?? String(v)
        return s == "-0" ? "0" : s
    }
}
