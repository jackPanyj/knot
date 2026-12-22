import Foundation

/// 简单算式：+ - * / ^ % ( )、小数、一元负号，支持 × ÷ 和全角括号。非法或没有运算符时返回 nil
enum Calculator {
    private enum Token: Equatable { case num(Double), op(Character), lparen, rparen }

    static func evaluate(_ input: String) -> Double? {
        guard let tokens = tokenize(joinThousands(input)), !tokens.isEmpty else { return nil }
        var p = Parser(tokens: tokens)
        guard let v = p.expr(), p.pos == tokens.count, p.hasOperator, v.isFinite else { return nil }
        return v
    }

    private static let thousands = try! NSRegularExpression(pattern: #"(?<![\d.,])\d{1,3}(?:,\d{3})+(?![\d,])"#)

    /// 1,234,567 → 1234567（前面 1～3 位、后面整整 3 位一组才算）
    private static func joinThousands(_ s: String) -> String {
        var out = s
        for m in thousands.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let r = Range(m.range, in: out) else { continue }
            out.replaceSubrange(r, with: out[r].filter { $0 != "," })
        }
        return out
    }

    static func format(_ v: Double) -> String {
        // 小到 12 位小数都显示不出来的，用科学计数法，别显示成 0
        if v != 0, abs(v) < 1e-9 { return String(format: "%.6g", v) }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 12
        f.usesGroupingSeparator = true
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    private static func tokenize(_ s: String) -> [Token]? {
        var out: [Token] = []
        var num = ""
        func flush() -> Bool {
            guard !num.isEmpty else { return true }
            guard num.filter({ $0 == "." }).count <= 1, num != ".", let v = Double(num) else { return false }
            out.append(.num(v))
            num = ""
            return true
        }
        for ch in s {
            switch ch {
            case "0"..."9", ".": num.append(ch)
            case " ", "\t", ",": guard flush() else { return nil }
            default:
                guard flush() else { return nil }
                switch ch {
                case "+", "-", "*", "/", "^", "%": out.append(.op(ch))
                case "×", "x", "X": out.append(.op("*"))
                case "÷": out.append(.op("/"))
                case "(", "（": out.append(.lparen)
                case ")", "）": out.append(.rparen)
                default: return nil
                }
            }
        }
        guard flush() else { return nil }
        return out
    }

    private struct Parser {
        let tokens: [Token]
        var pos = 0
        var hasOperator = false

        private var peek: Token? { pos < tokens.count ? tokens[pos] : nil }

        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while case .op(let o)? = peek, o == "+" || o == "-" {
                pos += 1
                hasOperator = true
                guard let r = term() else { return nil }
                v = o == "+" ? v + r : v - r
            }
            return v
        }

        mutating func term() -> Double? {
            guard var v = unary() else { return nil }
            while case .op(let o)? = peek, o == "*" || o == "/" {
                pos += 1
                hasOperator = true
                guard let r = unary() else { return nil }
                if o == "/" {
                    guard r != 0 else { return nil }
                    v /= r
                } else {
                    v *= r
                }
            }
            return v
        }

        /// 右结合；指数可以带负号（2^-2）
        mutating func power() -> Double? {
            guard let base = postfix() else { return nil }
            if case .op("^")? = peek {
                pos += 1
                hasOperator = true
                guard let e = unary() else { return nil }
                return pow(base, e)
            }
            return base
        }

        /// 负号比乘方后算：-2^2 = -4
        mutating func unary() -> Double? {
            if case .op(let o)? = peek, o == "-" || o == "+" {
                pos += 1
                guard let v = unary() else { return nil }
                return o == "-" ? -v : v
            }
            return power()
        }

        mutating func postfix() -> Double? {
            guard var v = primary() else { return nil }
            while case .op("%")? = peek {
                pos += 1
                hasOperator = true
                v /= 100
            }
            return v
        }

        mutating func primary() -> Double? {
            switch peek {
            case .num(let v)?:
                pos += 1
                return v
            case .lparen?:
                pos += 1
                guard let v = expr(), peek == .rparen else { return nil }
                pos += 1
                return v
            default:
                return nil
            }
        }
    }
}
