import Testing
import Foundation
@testable import Knot

@MainActor
struct RecordingCountdownTests {
    private func countdown(_ s: Int) -> RecordingCountdown {
        RecordingCountdown(seconds: s, sleep: { _ in })   // 测试里不真的等
    }

    @Test func ticksDownThenStarts() async {
        var ticks: [Int] = []
        let outcome = await countdown(3).run { ticks.append($0) }
        #expect(ticks == [3, 2, 1])
        #expect(outcome == .start)
    }

    /// ↩ / 空格 / 点一下：立刻开始，后面的数字不再走
    @Test func skipStartsImmediately() async {
        let cd = countdown(3)
        var ticks: [Int] = []
        let outcome = await cd.run { n in ticks.append(n); if n == 3 { cd.skip() } }
        #expect(ticks == [3])
        #expect(outcome == .start)
    }

    /// esc / 再按一次 ⌃⌘R：这次不录
    @Test func cancelStopsRecording() async {
        let cd = countdown(3)
        let outcome = await cd.run { n in if n == 2 { cd.cancel() } }
        #expect(outcome == .cancelled)
    }

    @Test func zeroSecondsStartsRightAway() async {
        var ticks: [Int] = []
        #expect(await countdown(0).run { ticks.append($0) } == .start)
        #expect(ticks.isEmpty)
    }

    /// 真的在等的时候按跳过：不用等满这一秒
    @Test func skipInterruptsWaiting() async {
        let cd = RecordingCountdown(seconds: 3, sleep: { try? await Task.sleep(for: $0) })
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(100)); cd.skip() }
        let start = Date()
        #expect(await cd.run { _ in } == .start)
        #expect(Date().timeIntervalSince(start) < 0.8)
    }

    @Test func settingDefaultsToThreeSeconds() {
        let d = UserDefaults(suiteName: "knot-cd-\(UUID().uuidString)")!
        let s = AppSettings(defaults: d)
        #expect(s.recordCountdown == 3)
        s.recordCountdown = 0
        #expect(AppSettings(defaults: d).recordCountdown == 0)
    }
}
