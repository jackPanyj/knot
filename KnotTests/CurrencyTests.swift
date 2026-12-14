import Testing
import Foundation
@testable import Knot

struct CurrencyParserTests {
    @Test func codeWithTarget() {
        #expect(CurrencyQuery.parse("100 usd to cny") == CurrencyQuery(amount: 100, from: "USD", to: "CNY"))
        #expect(CurrencyQuery.parse("100usd in jpy") == CurrencyQuery(amount: 100, from: "USD", to: "JPY"))
        #expect(CurrencyQuery.parse("50 eur = gbp") == CurrencyQuery(amount: 50, from: "EUR", to: "GBP"))
    }

    @Test func chineseNamesAndSymbols() {
        #expect(CurrencyQuery.parse("100美元") == CurrencyQuery(amount: 100, from: "USD", to: nil))
        #expect(CurrencyQuery.parse("100 美金 换成 港币") == CurrencyQuery(amount: 100, from: "USD", to: "HKD"))
        #expect(CurrencyQuery.parse("$25") == CurrencyQuery(amount: 25, from: "USD", to: nil))
        #expect(CurrencyQuery.parse("¥1,000") == CurrencyQuery(amount: 1000, from: "CNY", to: nil))
        #expect(CurrencyQuery.parse("3万日元转人民币") == CurrencyQuery(amount: 30000, from: "JPY", to: "CNY"))
        #expect(CurrencyQuery.parse("1.5k usd") == CurrencyQuery(amount: 1500, from: "USD", to: nil))
    }

    @Test func notCurrency() {
        for s in ["12*3", "safari", "100", "usd", "100 abc", "slack"] { #expect(CurrencyQuery.parse(s) == nil, "\(s)") }
    }

    @Test func defaultTarget() {
        #expect(CurrencyQuery(amount: 1, from: "USD", to: nil).target == "CNY")
        #expect(CurrencyQuery(amount: 1, from: "CNY", to: nil).target == "USD")
    }
}

struct CurrencyRatesTests {
    let json = #"{"result":"success","base_code":"USD","time_last_update_unix":1797206551,"rates":{"USD":1,"CNY":6.687954,"JPY":161.400256,"EUR":0.926923}}"#

    @Test func parseAndConvert() throws {
        let r = try CurrencyRates.parse(Data(json.utf8))
        #expect(r.updated == Date(timeIntervalSince1970: 1_797_206_551))
        let v = try #require(r.convert(100, from: "USD", to: "CNY"))
        #expect(abs(v - 668.7954) < 1e-6)
        let jpy = try #require(r.convert(1000, from: "JPY", to: "CNY"))
        #expect(abs(jpy - 1000 / 161.400256 * 6.687954) < 1e-9)
        #expect(r.convert(1, from: "USD", to: "XXX") == nil)
    }

    @Test func errorPayloadThrows() {
        #expect(throws: (any Error).self) { try CurrencyRates.parse(Data(#"{"result":"error","error-type":"x"}"#.utf8)) }
    }

    @Test func formatting() {
        #expect(CurrencyRates.format(668.7954, code: "CNY") == "668.80")
        #expect(CurrencyRates.format(16140.0256, code: "JPY") == "16,140")
        #expect(CurrencyRates.format(0.00123, code: "USD") == "0.00123")
    }
}

@MainActor
struct LauncherCurrencyTests {
    @Test func currencyRowComesFirst() throws {
        let rates = try CurrencyRates.parse(Data(#"{"result":"success","time_last_update_unix":1797206551,"rates":{"USD":1,"CNY":6.687954}}"#.utf8))
        let vm = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-cur-\(UUID().uuidString)")!))
        vm.rates = rates
        vm.query = "100 usd"
        guard case .currency(let c)? = vm.items.first else { Issue.record("no currency row: \(vm.items)"); return }
        #expect(c.from == "USD" && c.to == "CNY")
        #expect(c.resultText == "668.80")
    }

    @Test func noRatesShowsLoadingRow() {
        let vm = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-cur-\(UUID().uuidString)")!))
        vm.query = "100 usd"
        guard case .currency(let c)? = vm.items.first else { Issue.record("no currency row"); return }
        #expect(c.resultText == nil)
    }
}

struct CurrencyResultTests {
    @Test func wholeAmountHasNoDecimals() throws {
        let rates = try CurrencyRates.parse(Data(#"{"result":"success","time_last_update_unix":1797206551,"rates":{"USD":1,"CNY":6.687954}}"#.utf8))
        #expect(CurrencyResult(query: CurrencyQuery(amount: 100, from: "USD", to: nil), rates: rates).amountText == "100")
        #expect(CurrencyResult(query: CurrencyQuery(amount: 1.5, from: "USD", to: nil), rates: rates).amountText == "1.50")
    }
}
