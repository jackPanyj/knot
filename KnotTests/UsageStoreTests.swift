import Testing
import Foundation
@testable import Knot

struct UsageStoreTests {
    private func store() -> UsageStore { UsageStore(defaults: UserDefaults(suiteName: "jt-usage-\(UUID().uuidString)")!) }
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func frequentRanksHigher() {
        var s = store()
        for _ in 0..<5 { s.record("a", at: now.addingTimeInterval(-3 * 86_400)) }
        s.record("b", at: now.addingTimeInterval(-3 * 86_400))
        #expect(s.boost("a", now: now) > s.boost("b", now: now))
        #expect(s.boost("never", now: now) == 0)
    }

    @Test func recentBonus() {
        var s = store()
        s.record("old", at: now.addingTimeInterval(-3 * 86_400))
        s.record("new", at: now.addingTimeInterval(-3600))
        #expect(s.boost("new", now: now) > s.boost("old", now: now))
    }

    @Test func countBoostIsCapped() {
        var s = store()
        for _ in 0..<100 { s.record("a", at: now.addingTimeInterval(-3 * 86_400)) }
        #expect(s.boost("a", now: now) == 200)
    }

    @Test func persists() {
        let d = UserDefaults(suiteName: "jt-usage-\(UUID().uuidString)")!
        var s = UsageStore(defaults: d)
        s.record("a", at: now)
        #expect(UsageStore(defaults: d).boost("a", now: now) > 0)
    }
}
