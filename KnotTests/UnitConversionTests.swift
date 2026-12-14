import Testing
import Foundation
@testable import Knot

struct UnitConversionTests {
    private func r(_ q: String) -> String? { UnitConversion.convert(q).map { "\($0.resultText) \($0.toSymbol)" } }

    /// 没写目标单位：公制和英制互换，中文单位换成公制
    @Test func defaultTargets() {
        #expect(r("10 km") == "6.2137 mi")
        #expect(r("10km") == "6.2137 mi")
        #expect(r("1 mile") == "1.6093 km")
        #expect(r("30°C") == "86 °F")
        #expect(r("86 f") == "30 °C")
        #expect(r("5 斤") == "2.5 kg")
        #expect(r("70 kg") == "154.3236 lb")
        #expect(r("2 in") == "5.08 cm")
        #expect(r("6 ft") == "1.8288 m")
        #expect(r("100 km/h") == "62.1371 mph")
    }

    @Test func explicitTargets() {
        #expect(r("10 km to m") == "10,000 m")
        #expect(r("1 mile in km") == "1.6093 km")
        #expect(r("2 in in cm") == "5.08 cm")
        #expect(r("10 公里换成英里") == "6.2137 mi")
        #expect(r("3 公斤是多少斤") == "6 斤")
        #expect(r("1 亩 to m2") == "666.6667 m²")
        #expect(r("1 GB to MB") == "1,000 MB")
        #expect(r("1 GiB to MiB") == "1,024 MiB")
        #expect(r("1 l to ml") == "1,000 ml")
        #expect(r("0 c to k") == "273.15 K")
        #expect(r("-40 c") == "-40 °F")
    }

    @Test func rejectsOtherInput() {
        #expect(UnitConversion.convert("10 kg to km") == nil)   // 单位类型不一样
        #expect(UnitConversion.convert("100 usd") == nil)       // 货币交给货币换算
        #expect(UnitConversion.convert("hello") == nil)
        #expect(UnitConversion.convert("12*3") == nil)
        #expect(UnitConversion.convert("10") == nil)
        #expect(UnitConversion.convert("10 apples") == nil)
    }

    @Test func categoryAndCopyValue() throws {
        let u = try #require(UnitConversion.convert("10 km to m"))
        #expect(u.category == "长度")
        #expect(u.copyText == "10000")
        #expect(u.amountText == "10" && u.fromSymbol == "km")
    }
}

@MainActor
struct LauncherUnitTests {
    /// 单位换算排在最前面；货币换算照旧不受影响
    @Test func unitRowComesFirst() {
        let vm = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-unit-\(UUID().uuidString)")!))
        vm.query = "10 km"
        guard case .unit(let u)? = vm.items.first else { Issue.record("no unit row: \(vm.items)"); return }
        #expect(u.resultText == "6.2137" && u.toSymbol == "mi")
        vm.query = "100 usd"
        if case .unit? = vm.items.first { Issue.record("currency query shouldn't produce a unit row") }
    }
}
