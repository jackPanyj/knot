import Testing
import AppKit
@testable import Knot

@MainActor
struct PinnedWidgetTests {
    /// 新钉的卡默认在最上层（jack 12-14：桌面层会被窗口盖住）
    @Test func newPinDefaultsOnTop() {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-pin-\(UUID())")!)
        let store = WidgetDataStore(folder: FileManager.default.temporaryDirectory, runner: FakeRunner().run, builtinLoader: FakeBuiltinLoader().load)
        let m = PinnedWidgets(settings: st, store: store, open: { _ in })
        m.pin(BuiltinWidget.system.id)
        #expect(st.pinnedWidgets.first?.onTop == true)
        m.unpin(BuiltinWidget.system.id)
        #expect(st.pinnedWidgets.isEmpty)
    }

    @Test func settingsPersist() {
        let d = UserDefaults(suiteName: "knot-pin-\(UUID())")!
        let s = AppSettings(defaults: d)
        #expect(s.pinnedWidgets.isEmpty)
        s.pinnedWidgets = [PinnedWidget(id: "builtin.system", x: 100, y: 200, onTop: false)]
        #expect(AppSettings(defaults: d).pinnedWidgets == [PinnedWidget(id: "builtin.system", x: 100, y: 200, onTop: false)])
    }

    /// 钉出来的卡大小跟着首页上选的尺寸
    @Test func sizeFollowsWidgetSize() {
        let small = PinnedWidgetLayout.size(for: .small, scale: 1)
        let medium = PinnedWidgetLayout.size(for: .medium, scale: 1)
        let large = PinnedWidgetLayout.size(for: .large, scale: 1)
        #expect(medium.width == small.width * 2 + PinnedWidgetLayout.gap)
        #expect(medium.height == small.height)
        #expect(large.height == small.height * 2 + PinnedWidgetLayout.gap && large.width == medium.width)
    }

    /// 新钉的卡默认放屏幕右上角，往下错开，不会叠在一起，也不出屏幕
    @Test func defaultOriginCascades() {
        let vf = CGRect(x: 0, y: 0, width: 1500, height: 900)
        let size = CGSize(width: 200, height: 170)
        let a = PinnedWidgetLayout.defaultOrigin(index: 0, size: size, visible: vf)
        let b = PinnedWidgetLayout.defaultOrigin(index: 1, size: size, visible: vf)
        #expect(a.x + size.width <= vf.maxX && a.y + size.height <= vf.maxY)
        #expect(b.y < a.y)
        let far = PinnedWidgetLayout.defaultOrigin(index: 30, size: size, visible: vf)
        #expect(far.y >= vf.minY)
    }

    /// 桌面层在普通窗口下面、桌面图标上面；最上层要高过其他 App 的浮动面板（.floating）
    @Test func layers() {
        #expect(PinnedWidgetLayout.level(onTop: true).rawValue > NSWindow.Level.floating.rawValue)
        #expect(PinnedWidgetLayout.level(onTop: true).rawValue < NSWindow.Level.screenSaver.rawValue)
        let desk = PinnedWidgetLayout.level(onTop: false)
        #expect(desk.rawValue < NSWindow.Level.normal.rawValue)
        #expect(desk.rawValue > Int(CGWindowLevelForKey(.desktopIconWindow)))
    }

    /// 钉住的插件就算不在首页（放不下 / 被移除）也照样刷新
    @Test func pinnedPluginRefreshesEvenIfNotOnHome() async throws {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-pin-\(UUID().uuidString)")!)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knot-pin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "echo".write(to: dir.appendingPathComponent("a.5m.sh"), atomically: true, encoding: .utf8)
        st.widgetLayout = [BuiltinWidget.system.id]   // a 不在首页
        st.knownPlugins = ["a.5m.sh"]
        let runner = FakeRunner()
        let store = WidgetDataStore(folder: dir, runner: runner.run, builtinLoader: FakeBuiltinLoader().load)
        store.settings = st
        store.refreshPlugins(now: Date())
        try? await Task.sleep(for: .milliseconds(150))
        #expect(runner.calls.isEmpty)
        store.pinnedIDs = ["a.5m.sh"]
        for _ in 0..<50 where runner.calls.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(runner.calls == ["a.5m.sh"])
        #expect(store.plugin("a.5m.sh")?.output != nil)
    }
}
