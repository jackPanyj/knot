import Testing
import AppKit
import SwiftUI
@testable import Knot

@MainActor
struct PinnedCardFixTests {
    private func make(_ change: (AppSettings) -> Void = { _ in }) -> (AppSettings, PinnedWidgets) {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-pinfix-\(UUID())")!)
        change(st)
        let store = WidgetDataStore(folder: FileManager.default.temporaryDirectory, runner: FakeRunner().run, builtinLoader: FakeBuiltinLoader().load)
        return (st, PinnedWidgets(settings: st, store: store, open: { _ in }))
    }

    /// 重启后（还没打开过启动器）尺寸就要按设置里的大小算；之后改大小马上生效
    @Test func followsSettingsWithoutLauncher() async throws {
        let id = BuiltinWidget.system.id
        let (st, m) = make { $0.launcherSize = .standard; $0.pinnedWidgets = [PinnedWidget(id: BuiltinWidget.system.id, x: 100, y: 100, onTop: true)] }
        defer { m.unpin(id) }
        #expect(m.frame(of: id)?.size == PinnedWidgetLayout.size(for: st.widgetSize(id), scale: LauncherSize.standard.scale))
        st.setWidgetSize(.large, for: id)
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.frame(of: id)?.size == PinnedWidgetLayout.size(for: .large, scale: LauncherSize.standard.scale))
        st.launcherSize = .large
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.frame(of: id)?.size == PinnedWidgetLayout.size(for: .large, scale: LauncherSize.large.scale))
    }

    /// 外接屏拔掉后，原来放在那块屏上的卡要挪回看得见的地方
    @Test func offScreenCardComesBack() {
        let screens = [CGRect(x: 0, y: 0, width: 1500, height: 900)]
        let size = CGSize(width: 200, height: 160)
        let inside = CGPoint(x: 300, y: 300)
        #expect(PinnedWidgetLayout.visibleOrigin(inside, size: size, screens: screens) == inside)
        let half = CGPoint(x: 1400, y: 300)
        #expect(PinnedWidgetLayout.visibleOrigin(half, size: size, screens: screens) == half)
        let back = PinnedWidgetLayout.visibleOrigin(CGPoint(x: 2600, y: 1200), size: size, screens: screens)
        #expect(screens[0].contains(CGRect(origin: back, size: size)))
    }

    /// 钉住的番茄钟：点一下开始，再点暂停；跳过、停止在右键菜单里
    @Test func pinnedPomodoroRespondsToClick() {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-pinfix-\(UUID())")!)
        let store = WidgetDataStore(folder: FileManager.default.temporaryDirectory, runner: FakeRunner().run, builtinLoader: FakeBuiltinLoader().load)
        let timer = Pomodoro(defaults: UserDefaults(suiteName: "knot-pinfix-\(UUID())")!)
        let id = BuiltinWidget.pomodoro.id
        let m = PinnedWidgets(settings: st, store: store, pomodoro: timer, open: { _ in })
        m.pin(id)
        defer { m.unpin(id); timer.stop() }
        let idle = m.menu(of: id)?.items.count ?? 0
        m.tap(id)
        #expect(timer.isRunning)
        #expect(m.menu(of: id)?.items.count == idle + 2)
        m.tap(id)
        #expect(!timer.isRunning && timer.state != .idle)
    }
}

struct WindowRetryTests {
    /// 对方 App 每次都回应很慢：按时间算，到点就不再试，不能按次数算
    @Test func stopsByClock() async {
        var tries = 0
        let start = Date()
        await AppOpener.retry(within: 0.2, every: 0.01) { tries += 1; Thread.sleep(forTimeInterval: 0.08); return false }
        #expect(tries <= 4)
        #expect(Date().timeIntervalSince(start) < 1)
    }

    @Test func stopsWhenDone() async {
        var tries = 0
        await AppOpener.retry(within: 5, every: 0.01) { tries += 1; return tries == 3 }
        #expect(tries == 3)
    }
}

struct WindowShadowTests {
    /// 带窗口阴影：窗口本身一个像素都不缩，四周多出阴影的边
    @Test func shadowIsAddedAround() throws {
        let c = CGContext(data: nil, width: 100, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
        let img = c.makeImage()!
        let style = CaptureStyle(shadow: false, corner: .none, background: .transparent)
        let out = ImageStyler.output(img, scale: 2, isWindow: true, windowShadow: true, style: style)
        let m = Int(ImageStyler.shadowMargin * 2)
        #expect(out.width == 100 + m * 2 && out.height == 80 + m * 2)
        #expect(pixel(out, m, m) == (0, 0, 255, 255))
        #expect(pixel(out, m + 99, m + 79) == (0, 0, 255, 255))
        #expect(pixel(out, m + 50, m + 80 + 6).a > 0)
        #expect(ImageStyler.output(img, scale: 2, isWindow: true, windowShadow: false, style: style).width == 100)
    }
}

@MainActor
struct ModalOffMainQueueTests {
    /// 弹窗开着时主队列要照常跑（不然录屏、字幕、番茄钟都会停住）
    @Test func mainQueueKeepsRunning() async {
        var ran = false
        let seen = await ModalAlert.run {
            DispatchQueue.main.async { ran = true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            return ran
        }
        #expect(seen)
    }
}

struct TokscaleWaitTests {
    /// 榜单很慢时不等它：先出额度，读完了下次用
    @Test func slowBoardDoesNotBlock() async throws {
        let now = Date()
        let loader = TokscaleBoard.Loader { _, n in
            try? await Task.sleep(for: .milliseconds(400))
            return TokscaleBoard(tokens: [5, 1], total: 2, complete: true, fetched: n)
        }
        let start = Date()
        #expect(await loader.load(mine: 3, now: now, wait: 0.05) == nil)
        #expect(Date().timeIntervalSince(start) < 0.3)
        try await Task.sleep(for: .milliseconds(600))
        #expect(await loader.load(mine: 3, now: now, wait: 0.05)?.total == 2)
    }

    /// 刚失败过，10 分钟内不再去连
    @Test func remembersFailure() async {
        let calls = LastValue<Int>()
        let loader = TokscaleBoard.Loader { _, _ in calls.set((calls.get() ?? 0) + 1); return nil }
        let now = Date()
        #expect(await loader.load(mine: 3, now: now, wait: 1) == nil)
        #expect(await loader.load(mine: 3, now: now.addingTimeInterval(60), wait: 1) == nil)
        #expect(calls.get() == 1)
        _ = await loader.load(mine: 3, now: now.addingTimeInterval(700), wait: 1)
        #expect(calls.get() == 2)
    }
}

@MainActor
struct SmallWindowFixTests {
    /// 点红色关闭按钮也要放掉视频，不能在后台接着播
    @Test func closingTrimWindowStopsPlayer() {
        let w = VideoTrimWindow(url: URL(fileURLWithPath: "/tmp/none.mp4"), onDone: { _ in })
        #expect(w.hasPlayer)
        w.close()
        #expect(!w.hasPlayer)
    }

    /// 「获取模型」返回时服务可能已经换了或删了：按 id 写，找不到就不写
    @Test func providerUpdatesByID() {
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-prov-\(UUID())")!)
        let a = AIProvider.make(.ollama), b = AIProvider.make(.ollama)
        st.aiProviders = [a, b]
        st.updateProvider(b.id) { $0.models = ["m"] }
        #expect(st.aiProviders[1].models == ["m"] && st.aiProviders[0].models == a.models)
        st.aiProviders.removeLast()
        st.updateProvider(b.id) { $0.models = ["x"] }
        #expect(st.aiProviders.count == 1)
    }

    @Test func ratesUseLocalFetchTime() {
        let now = Date()
        var r = CurrencyRates(rates: ["USD": 1], updated: now.addingTimeInterval(-20 * 3600))
        #expect(r.isStale(now: now))
        r.fetched = now.addingTimeInterval(-3600)
        #expect(!r.isStale(now: now))
    }

    @Test func notchMenuBarHeight() {
        let f = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(MenuBarHider.menuBarHeight(frame: f, visible: CGRect(x: 0, y: 0, width: 1512, height: 944), safeTop: 32, thickness: 24) == 38)
        #expect(MenuBarHider.menuBarHeight(frame: f, visible: f, safeTop: 32, thickness: 24) == 32)
    }
}
