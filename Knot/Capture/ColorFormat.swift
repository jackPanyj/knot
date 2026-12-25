import Foundation

/// 取色复制出去的写法
enum ColorFormat: String, CaseIterable, Sendable {
    case hex, rgb, hsl, oklch

    var title: String { rawValue.uppercased() }

    /// ⇧ 换下一种
    var next: ColorFormat {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// 几个颜色，每行一个
    func string(_ colors: [RGBA]) -> String { colors.map { string($0) }.joined(separator: "\n") }

    /// CSS 里能直接用的写法；半透明的带上透明度
    func string(_ c: RGBA) -> String {
        let alpha = c.a < 1 ? Self.number(Double(c.a), 3) : nil
        let (r, g, b) = (Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
        switch self {
        case .hex: return String(format: "#%02X%02X%02X", r, g, b) + (alpha == nil ? "" : String(format: "%02X", Int((c.a * 255).rounded())))
        case .rgb: return alpha.map { "rgba(\(r), \(g), \(b), \($0))" } ?? "rgb(\(r), \(g), \(b))"
        case .hsl:
            let (h, s, l) = ColorMath.hsl(c)
            let v = "\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%"
            return alpha.map { "hsla(\(v), \($0))" } ?? "hsl(\(v))"
        case .oklch:
            let (l, chroma, h) = ColorMath.oklch(c)
            // 位数再少，鲜艳的颜色读回来会差好几级
            let ch = Self.number(chroma, 4)
            return "oklch(\(Self.number(l, 4)) \(ch) \(ch == "0" ? "0" : Self.number(h, 2))\(alpha.map { " / \($0)" } ?? ""))"
        }
    }

    /// 固定小数位，去掉末尾的 0
    private static func number(_ v: Double, _ digits: Int) -> String {
        var s = String(format: "%.\(digits)f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }
}

/// 启动器里输入颜色值：列出别的写法（已经是输入的那种就不列）
enum ColorConversion {
    static func formats(for raw: String) -> (color: RGBA, formats: [ColorFormat])? {
        guard let c = ColorText.parse(raw) else { return nil }
        return (c, ColorFormat.allCases.filter { plain($0.string(c)) != plain(raw) })
    }

    private static func plain(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace } }
}

/// 认一段文字是不是颜色值
enum ColorText {
    /// 比这更长的不当颜色看（剪贴板列表每行都要判断一次）
    static let maxBytes = 64

    /// "#RGB"、"#RRGGBB"、"#RRGGBBAA"、rgb()、rgba()、hsl()、hsla()、oklch()；逗号、空格分隔都行。不是纯颜色值返回 nil
    static func parse(_ raw: String) -> RGBA? {
        guard raw.utf8.count <= maxBytes else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("#") { return hex(String(s.dropFirst())) }
        guard s.hasSuffix(")"), let open = s.firstIndex(of: "(") else { return nil }
        let parts = s[s.index(after: open)..<s.index(before: s.endIndex)]
            .split { $0 == "," || $0 == "/" || $0.isWhitespace }.map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        var color: RGBA
        switch s[..<open] {
        case "rgb", "rgba":
            let v = parts.prefix(3).compactMap { value($0, max: 255, percentOf: 255) }
            guard v.count == 3 else { return nil }
            color = rounded(v[0] / 255, v[1] / 255, v[2] / 255)
        case "hsl", "hsla":
            guard let h = angle(parts[0]), let sat = value(parts[1], max: 100, percentOf: 100), let l = value(parts[2], max: 100, percentOf: 100) else { return nil }
            let c = ColorMath.rgb(h: h, s: sat / 100, l: l / 100)
            color = rounded(c.0, c.1, c.2)
        case "oklch":
            guard let l = value(parts[0], max: 1, percentOf: 1), let chroma = value(parts[1], max: 0.5, percentOf: 0.4), let h = angle(parts[2]) else { return nil }
            let c = ColorMath.rgb(okL: l, c: chroma, h: h)
            color = rounded(c.0, c.1, c.2)
        default: return nil
        }
        if parts.count == 4 {
            guard let a = value(parts[3], max: 1, percentOf: 1) else { return nil }
            color.a = CGFloat(a)
        }
        return color
    }

    private static func hex(_ hex: String) -> RGBA? {
        guard [3, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit), let v = UInt64(hex, radix: 16) else { return nil }
        switch hex.count {
        case 3:
            let r = (v >> 8) & 0xF, g = (v >> 4) & 0xF, b = v & 0xF
            return RGBA(hex: UInt32((r * 17) << 16 | (g * 17) << 8 | (b * 17)))
        case 6:
            return RGBA(hex: UInt32(v))
        default:
            var c = RGBA(hex: UInt32(v >> 8))
            c.a = CGFloat(v & 0xFF) / 255
            return c
        }
    }

    private static func number(_ s: some StringProtocol) -> Double? {
        // Double("nan")、Double("inf")、Double("0x10") 都能读出来，这里只要普通的数
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-" || $0 == "+") }) else { return nil }
        return Double(s)
    }

    /// 0～max 的数，或者百分数（100% = percentOf）
    private static func value(_ s: String, max: Double, percentOf full: Double) -> Double? {
        if s.hasSuffix("%") {
            guard let p = number(s.dropLast()), (0...100).contains(p) else { return nil }
            return p / 100 * full
        }
        guard let v = number(s), (0...max).contains(v) else { return nil }
        return v
    }

    private static func angle(_ s: String) -> Double? { number(s.hasSuffix("deg") ? String(s.dropLast(3)) : s) }

    /// 超出 sRGB 的收回来，取整到 8 位
    private static func rounded(_ r: Double, _ g: Double, _ b: Double) -> RGBA {
        func byte(_ v: Double) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return RGBA(hex: byte(r) << 16 | byte(g) << 8 | byte(b))
    }
}

/// sRGB 和 HSL、OKLCH 互转（各分量 0～1，色相 0～360）
enum ColorMath {
    static func hsl(_ c: RGBA) -> (h: Double, s: Double, l: Double) {
        let r = Double(c.r), g = Double(c.g), b = Double(c.b)
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo, l = (hi + lo) / 2
        guard d > 0 else { return (0, 0, l) }
        let s = d / (1 - abs(2 * l - 1))
        let h = hi == r ? (g - b) / d : hi == g ? (b - r) / d + 2 : (r - g) / d + 4
        return ((h * 60 + 360).truncatingRemainder(dividingBy: 360), s, l)
    }

    static func rgb(h: Double, s: Double, l: Double) -> (Double, Double, Double) {
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> Double {
            let k = (n + wrap(h) / 30).truncatingRemainder(dividingBy: 12)
            return l - a * max(-1, min(k - 3, 9 - k, 1))
        }
        return (f(0), f(8), f(4))
    }

    /// 矩阵来自 Björn Ottosson 的 OKLab 定义
    static func oklch(_ c: RGBA) -> (l: Double, c: Double, h: Double) {
        let r = linear(Double(c.r)), g = linear(Double(c.g)), b = linear(Double(c.b))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let okA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let okB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, hypot(okA, okB), wrap(atan2(okB, okA) * 180 / .pi))
    }

    static func rgb(okL: Double, c: Double, h: Double) -> (Double, Double, Double) {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        let l = pow(okL + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(okL - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(okL - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }

    private static func wrap(_ h: Double) -> Double { (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
    private static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private static func gamma(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
}
