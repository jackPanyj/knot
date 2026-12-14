import Testing
import Foundation
@testable import Knot

struct CPUSamplerTests {
    private func ticks(_ user: UInt32, _ idle: UInt32) -> [CPUTicks] { [CPUTicks(user: user, system: 0, idle: idle, nice: 0)] }
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func usageFromDelta() {
        #expect(CPUSampler.usage(from: ticks(100, 100), to: ticks(150, 250)) == 0.25)
    }

    @Test func firstReadHasNoBaseline() {
        var s = CPUSampler()
        #expect(s.read(now: t0, ticks: ticks(0, 0)).usage == nil)
    }

    @Test func withinThirtySecondsReusesLastValue() {
        var s = CPUSampler()
        _ = s.read(now: t0, ticks: ticks(0, 0))
        let a = s.read(now: t0.addingTimeInterval(60), ticks: ticks(30, 90))
        #expect(a.usage == 0.25 && a.windowSec == 60)
        // 10 秒后又读一次（比如打开期间每 2 秒刷新）：沿用 0.25，不按这 10 秒算
        let b = s.read(now: t0.addingTimeInterval(70), ticks: ticks(100, 90))
        #expect(b.usage == 0.25 && b.windowSec == 60)
    }

    @Test func staleBaselineReturnsNil() {
        var s = CPUSampler()
        _ = s.read(now: t0, ticks: ticks(0, 0))
        #expect(s.read(now: t0.addingTimeInterval(3600), ticks: ticks(10, 10)).usage == nil)
    }

    @Test func liveUsesShortWindow() {
        var s = CPUSampler()
        _ = s.read(now: t0, ticks: ticks(0, 0))
        // 打开期间的实时刷新：允许短窗口
        let r = s.read(now: t0.addingTimeInterval(2), ticks: ticks(1, 1), minWindow: 2)
        #expect(r.usage == 0.5 && r.windowSec == 2)
    }
}

struct MemoryAndFormatTests {
    @Test func usedMemoryMatchesActivityMonitorFormula() {
        let used = SystemStats.usedMemory(anonymous: 1000, purgeable: 100, wired: 300, compressed: 200, pageSize: 16384)
        #expect(used == UInt64(1400) * 16384)
    }

    @Test func cost() {
        #expect(Formatters.cost(1028.4) == "$1,028")
        #expect(Formatters.cost(99.456) == "$99.46")
        #expect(Formatters.cost(0) == "$0.00")
    }

    @Test func tokens() {
        #expect(Formatters.tokens(289_483_899) == "2.9 亿")
        #expect(Formatters.tokens(54_321) == "5 万")
        #expect(Formatters.tokens(999) == "999")
    }

    @Test func bytes() {
        #expect(Formatters.gigabytes(122 * 1_073_741_824) == "122G")
    }
}
