import Testing
@testable import Knot

struct CalculatorTests {
    @Test func precedence() { #expect(Calculator.evaluate("2+3*4") == 14) }
    @Test func power() { #expect(Calculator.evaluate("2^10") == 1024) }
    @Test func powerIsRightAssociative() { #expect(Calculator.evaluate("2^3^2") == 512) }
    @Test func percent() { #expect(Calculator.evaluate("15%") == 0.15) }
    @Test func percentOfExpression() { #expect(Calculator.evaluate("200*15%") == 30) }
    @Test func parens() { #expect(Calculator.evaluate("(1+2)*(3+4)") == 21) }
    @Test func unaryMinus() { #expect(Calculator.evaluate("-3+5") == 2) }
    @Test func decimalsAndSpaces() { #expect(Calculator.evaluate(" 1.5 * 4 ") == 6) }
    @Test func chineseOperators() {
        #expect(Calculator.evaluate("6×7") == 42)
        #expect(Calculator.evaluate("9÷3") == 3)
        #expect(Calculator.evaluate("（1+1）*2") == 4)
    }
    @Test func invalidReturnsNil() {
        for s in ["1/0", "(", "abc", "2**", "1+", ")", "1..2", "2(3)"] { #expect(Calculator.evaluate(s) == nil, "\(s)") }
    }
    @Test func plainNumberIsNil() {
        #expect(Calculator.evaluate("42") == nil)
        #expect(Calculator.evaluate("-5") == nil)
    }
    @Test func format() {
        #expect(Calculator.format(14) == "14")
        #expect(Calculator.format(0.15) == "0.15")
        #expect(Calculator.format(1.0 / 3) == "0.333333333333")
        #expect(Calculator.format(1234567) == "1,234,567")
    }
}
