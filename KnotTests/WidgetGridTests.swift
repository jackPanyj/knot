import Testing
import Foundation
@testable import Knot

struct WidgetGridPackTests {
    typealias P = WidgetGrid.Placement

    @Test func spans() {
        #expect(WidgetSize.small.span == (1, 1))
        #expect(WidgetSize.medium.span == (2, 1))
        #expect(WidgetSize.large.span == (2, 2))
    }

    /// 三张小卡：一排，3 列铺满
    @Test func threeSmallFillOneRow() {
        let g = WidgetGrid.pack(["a", "b", "c"], size: { _ in .small })
        #expect(g.placements == [P(id: "a", col: 0, row: 0, w: 1, h: 1), P(id: "b", col: 1, row: 0, w: 1, h: 1), P(id: "c", col: 2, row: 0, w: 1, h: 1)])
        #expect(g.cols == 3 && g.rows == 1)
        #expect(g.hidden.isEmpty)
    }

    /// 中卡放不进第一排剩下的 1 格，就到第二排
    @Test func firstFitRowMajor() {
        let sizes: [String: WidgetSize] = ["s": .small, "m1": .medium, "m2": .medium]
        let g = WidgetGrid.pack(["s", "m1", "m2"], size: { sizes[$0]! })
        #expect(g.placements == [P(id: "s", col: 0, row: 0, w: 1, h: 1), P(id: "m1", col: 1, row: 0, w: 2, h: 1), P(id: "m2", col: 0, row: 1, w: 2, h: 1)])
        #expect(g.cols == 3 && g.rows == 2)
    }

    /// 大卡占 2×2，后面的小卡填右边；放不下的进 hidden
    @Test func largeAndOverflow() {
        let sizes: [String: WidgetSize] = ["L": .large, "m": .medium]
        let ids = ["L", "a", "b", "c", "d", "m"]
        let g = WidgetGrid.pack(ids, size: { sizes[$0] ?? .small })
        #expect(g.placements.map(\.id) == ["L", "a", "b", "c", "d"])
        #expect(g.placements[0] == P(id: "L", col: 0, row: 0, w: 2, h: 2))
        #expect(g.placements[3] == P(id: "c", col: 2, row: 1, w: 1, h: 1))
        #expect(g.hidden == ["m"])
        #expect(g.cols == 4 && g.rows == 2)
    }

    /// 后面的小卡可以补进前面的空位（和 iPhone 一样按位置找空格）
    @Test func smallFillsEarlierGap() {
        let sizes: [String: WidgetSize] = ["m1": .medium, "s1": .small, "m2": .medium, "s2": .small]
        let g = WidgetGrid.pack(["m1", "s1", "m2", "s2"], size: { sizes[$0]! })
        #expect(g.placements.first { $0.id == "s2" } == P(id: "s2", col: 3, row: 0, w: 1, h: 1))
        #expect(g.placements.first { $0.id == "m2" } == P(id: "m2", col: 0, row: 1, w: 2, h: 1))
    }

    @Test func ninthSmallHidden() {
        let ids = (1...9).map { "s\($0)" }
        let g = WidgetGrid.pack(ids, size: { _ in .small })
        #expect(g.placements.count == 8)
        #expect(g.hidden == ["s9"])
    }

    @Test func empty() {
        let g = WidgetGrid.pack([], size: { _ in .small })
        #expect(g.placements.isEmpty && g.cols == 0 && g.rows == 0)
    }
}

struct WidgetFitTests {
    /// 按实际尺寸（去掉缩放）判断宽 / 高
    @Test func classifiesByRealSize() {
        #expect(WidgetFit(width: 174, height: 167, scale: 1) == WidgetFit(wide: false, tall: false))
        #expect(WidgetFit(width: 357, height: 167, scale: 1) == WidgetFit(wide: true, tall: false))
        #expect(WidgetFit(width: 174, height: 343, scale: 1) == WidgetFit(wide: false, tall: true))
        #expect(WidgetFit(width: 410, height: 395, scale: 1.15) == WidgetFit(wide: true, tall: true))
        #expect(WidgetFit(width: 200, height: 192, scale: 1.15) == WidgetFit(wide: false, tall: false))
    }
}

@MainActor
struct WidgetSizeSettingsTests {
    /// 默认：系统、插件 = 中；天气、日历 = 小；改了能存住
    @Test func defaultsAndPersist() {
        let d = UserDefaults(suiteName: "knot-size-\(UUID())")!
        let s = AppSettings(defaults: d)
        #expect(s.widgetSize(BuiltinWidget.system.id) == .medium)
        #expect(s.widgetSize(BuiltinWidget.weather.id) == .small)
        #expect(s.widgetSize(BuiltinWidget.calendar.id) == .small)
        #expect(s.widgetSize("10-ai.5m.py") == .medium)
        s.setWidgetSize(.large, for: BuiltinWidget.weather.id)
        #expect(AppSettings(defaults: d).widgetSize(BuiltinWidget.weather.id) == .large)
    }

    /// 首页只跑放得下的卡
    @Test func storeRunsOnlyPlaced() async throws {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-place-\(UUID())")!)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-place-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let names = ["a.5m.sh", "b.5m.sh", "c.5m.sh", "d.5m.sh"]
        for n in names { try "echo".write(to: dir.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        st.widgetLayout = [BuiltinWidget.system.id] + names   // 系统中 + 插件全是中：只放得下 4 张，d 放不下
        st.knownPlugins = names
        let runner = FakeRunner()
        let store = WidgetDataStore(folder: dir, runner: runner.run, builtinLoader: FakeBuiltinLoader().load)
        store.settings = st
        store.refreshPlugins(now: Date())
        for _ in 0..<100 where Set(runner.calls).count < 3 { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(store.visibleIDs == [BuiltinWidget.system.id, "a.5m.sh", "b.5m.sh", "c.5m.sh"])
        #expect(store.grid.hidden == ["d.5m.sh"])
        #expect(Set(runner.calls) == ["a.5m.sh", "b.5m.sh", "c.5m.sh"])
    }
}
