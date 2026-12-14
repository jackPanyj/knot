import Foundation
import Testing
@testable import Knot

struct CarouselPagesTests {
    @Test func pagesInheritCardIconAndTint() throws {
        let out = try PluginOutput.decode(Data(#"{"title":"AI","icon":"sparkles","tint":"orange","pages":[{"title":"花费","value":"今 $17","chart":{"points":[]}},{"title":"Tokens","tint":"blue","stat":{"text":"3"}}]}"#.utf8))
        let pages = CardPage.pages(out)
        #expect(pages.map(\.title) == ["花费", "Tokens"])
        #expect(pages.map(\.icon) == ["sparkles", "sparkles"])
        #expect(pages[0].trailing == "今 $17")
        if case .stat(let st) = pages[1].body { #expect(st.text == "3") } else { Issue.record("page 2 should be stat") }
    }

    @Test func chartLabels() {
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 本地
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let today = f.string(from: now)
        #expect(ChartLabels.short("2026-12-14") == "12-14")
        #expect(ChartLabels.short("周一") == "周一")
        #expect(ChartLabels.last(today, now: now) == "今天")
        #expect(ChartLabels.last("2026-12-01", now: now) == "12-01")
        #expect(ChartLabels.number(1234, unit: "$", suffix: nil) == "$1,234")
        #expect(ChartLabels.number(3.5, unit: nil, suffix: " 人") == "3.50 人")
    }

    @Test func nextWrapsAround() {
        #expect(Carousel.next(0, count: 3) == 1)
        #expect(Carousel.next(2, count: 3) == 0)
        #expect(Carousel.next(0, count: 0) == 0)
    }
}

struct ScrollPagerTests {
    let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func trackpadSwipeTurnsOncePerGesture() {
        var p = ScrollPager()
        #expect(p.feed(deltaY: -5, gesture: .began, at: t0) == nil)
        #expect(p.feed(deltaY: -20, gesture: .changed, at: t0) == 1) // 往上推 = 下一页
        #expect(p.feed(deltaY: -40, gesture: .changed, at: t0) == nil) // 同一次手势不再翻
        #expect(p.feed(deltaY: 0, gesture: .ended, at: t0) == nil)
        #expect(p.feed(deltaY: 30, gesture: .began, at: t0.addingTimeInterval(1)) == -1)
    }

    @Test func momentumIsIgnored() {
        var p = ScrollPager()
        #expect(p.feed(deltaY: -80, gesture: .momentum, at: t0) == nil)
    }

    @Test func mouseWheelHasCooldown() {
        var p = ScrollPager()
        #expect(p.feed(deltaY: 1, gesture: .wheel, at: t0) == -1)
        #expect(p.feed(deltaY: 1, gesture: .wheel, at: t0.addingTimeInterval(0.1)) == nil)
        #expect(p.feed(deltaY: -1, gesture: .wheel, at: t0.addingTimeInterval(0.5)) == 1)
    }

    @Test func clampedStep() {
        #expect(Carousel.step(0, by: -1, count: 3) == 0)
        #expect(Carousel.step(2, by: 1, count: 3) == 2)
        #expect(Carousel.step(1, by: 1, count: 3) == 2)
    }
}
