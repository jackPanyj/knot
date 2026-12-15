import Testing
import Foundation
@testable import Knot

struct MemoryWatchTests {
    @Test func readsFootprint() {
        let m = MemoryStats.current()
        #expect(m.now > 5)
        #expect(m.peak >= m.now)
    }

    /// 峰值比上次记下的高出 100 MB 以上才记一笔，免得刷屏
    @Test func logsOnlyBigJumps() {
        #expect(MemoryWatch.shouldLog(peak: 300, lastLogged: 0))
        #expect(!MemoryWatch.shouldLog(peak: 150, lastLogged: 100))
        #expect(MemoryWatch.shouldLog(peak: 201, lastLogged: 100))
    }

    /// 记下最近做过的操作（最多 8 条），峰值上涨时一起写进日志，才知道是哪个功能涨的
    @Test func remembersRecentActions() {
        let w = MemoryWatch()
        for i in 0..<10 { w.note("a\(i)") }
        #expect(w.recent.count == 8)
        #expect(w.recent.first == "a2" && w.recent.last == "a9")
        let line = w.check(now: 250, peak: 700)
        #expect(line?.contains("700") == true)
        #expect(line?.contains("a9") == true)
        #expect(w.check(now: 250, peak: 720) == nil)   // 没再涨 100 MB，不重复记
        #expect(w.recent.isEmpty)   // 记过之后清空，下次只列新操作
    }

    /// 每 5 秒采样；日志只列峰值前 30 秒内的操作，隔夜之前的旧操作不算
    @Test func listsOnlyActionsNearThePeak() {
        #expect(MemoryWatch.sampleInterval == 5)
        let w = MemoryWatch()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        w.note("old", at: t0)
        w.note("capture", at: t0.addingTimeInterval(3600))
        w.note("capture:copy", at: t0.addingTimeInterval(3602))
        let line = w.check(now: 200, peak: 600, at: t0.addingTimeInterval(3605))
        #expect(line?.contains("capture:copy") == true)
        #expect(line?.contains("old") == false)
        #expect(line?.contains("peak 600 MB") == true)
    }

    /// 反馈文件里带上 Knot 当时的内存
    @Test func feedbackIncludesMemory() {
        #expect(FeedbackBundle.systemInfo().contains("Knot 内存"))
    }
}
