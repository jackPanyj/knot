import Foundation

/// 简单算式：+ - * / ^ % ( )、小数、一元负号，支持 × ÷ 和全角括号。非法或没有运算符时返回 nil
enum Calculator {
    private enum Token: Equatable { case num(Double), op(Character), lparen, rparen }

    static func evaluate(_ input: String) -> Double? {
        guard let tokens = tokenize(input), !tokens.isEmpty else { return nil }
        var p = Parser(tokens: tokens)
        guard let v = p.expr(), p.pos == tokens.count, p.hasOperator, v.isFinite else { return nil }
        return v
    }

    static func format(_ v: Double) -> String {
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
            guard var v = power() else { return nil }
            while case .op(let o)? = peek, o == "*" || o == "/" {
                pos += 1
                hasOperator = true
                guard let r = power() else { return nil }
                if o == "/" {
                    guard r != 0 else { return nil }
                    v /= r
                } else {
                    v *= r
                }
            }
            return v
        }

        /// 右结合
        mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            if case .op("^")? = peek {
                pos += 1
                hasOperator = true
                guard let e = power() else { return nil }
                return pow(base, e)
            }
            return base
        }

        mutating func unary() -> Double? {
            if case .op(let o)? = peek, o == "-" || o == "+" {
                pos += 1
                guard let v = unary() else { return nil }
                return o == "-" ? -v : v
            }
            return postfix()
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
