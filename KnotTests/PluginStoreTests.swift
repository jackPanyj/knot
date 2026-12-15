import Testing
import Foundation
@testable import Knot

/// 记录插件被跑了几次；可以让它失败
final class FakeRunner: @unchecked Sendable {
    // 插件是并发跑的，记录调用要加锁，否则会丢
    private let lock = NSLock()
    private var _calls: [String] = []
    var calls: [String] { lock.withLock { _calls } }
    var fail: Set<String> = []
    func run(_ f: PluginFile) async throws -> PluginOutput {
        let n = lock.withLock { _calls.append(f.name); return _calls.count }
        if fail.contains(f.name) { throw WidgetError.message("坏了") }
        return try PluginOutput.decode(Data(#"{"title":"\#(f.name)","stat":{"text":"\#(n)"}}"#.utf8))
    }
}

/// 每个插件跑 0.3 秒，记录同时在跑的最大个数
final class SlowRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private(set) var maxConcurrent = 0
    func run(_ f: PluginFile) async throws -> PluginOutput {
        lock.withLock { running += 1; maxConcurrent = max(maxConcurrent, running) }
        try await Task.sleep(for: .milliseconds(300))
        lock.withLock { running -= 1 }
        return try PluginOutput.decode(Data(#"{"title":"\#(f.name)","stat":{"text":"1"}}"#.utf8))
    }
}

@MainActor
struct PluginStoreTests {
    private func folder(_ names: [String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for n in names { try "echo".write(to: dir.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        return dir
    }

    private func settle(_ store: WidgetDataStore) async {
        for _ in 0..<50 where store.plugins.contains(where: \.loading) { try? await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func discoversAndRunsInFileOrder() async throws {
        let fake = FakeRunner()
        let store = WidgetDataStore(folder: try folder(["b.1m.sh", "a.5m.py"]), runner: fake.run)
        store.refreshPlugins(now: Date())
        await settle(store)
        #expect(store.plugins.map(\.id) == ["a.5m.py", "b.1m.sh"])
        #expect(Set(fake.calls) == ["a.5m.py", "b.1m.sh"])
        #expect(store.plugins[0].output?.title == "a.5m.py")
    }

    @Test func respectsInterval() async throws {
        let fake = FakeRunner()
        let store = WidgetDataStore(folder: try folder(["a.1m.sh"]), runner: fake.run)
        // 固定在中午：跨过午夜会因为「不是同一天」多刷新一次，晚上 11 点后跑就失败
        let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        store.refreshPlugins(now: t0); await settle(store)
        store.refreshPlugins(now: t0.addingTimeInterval(30)); await settle(store)
        #expect(fake.calls.count == 1)
        store.refreshPlugins(now: t0.addingTimeInterval(61)); await settle(store)
        #expect(fake.calls.count == 2)
    }

    @Test func failureKeepsOldOutputAndRetriesAfterAMinute() async throws {
        let fake = FakeRunner()
        let store = WidgetDataStore(folder: try folder(["a.1h.sh"]), runner: fake.run)
        // 固定在中午：跨过午夜会因为「不是同一天」多刷新一次，晚上 11 点后跑就失败
        let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        store.refreshPlugins(now: t0); await settle(store)
        fake.fail = ["a.1h.sh"]
        store.refreshPlugins(now: t0.addingTimeInterval(3601)); await settle(store)
        #expect(store.plugins[0].output?.title == "a.1h.sh")
        #expect(store.plugins[0].error == "坏了")
        store.refreshPlugins(now: t0.addingTimeInterval(3601 + 30)); await settle(store)
        #expect(fake.calls.count == 2)
        fake.fail = []
        store.refreshPlugins(now: t0.addingTimeInterval(3601 + 61)); await settle(store)
        #expect(fake.calls.count == 3)
        #expect(store.plugins[0].error == nil)
    }

    @Test func removedPluginDisappears() async throws {
        let dir = try folder(["a.5m.sh", "b.5m.sh"])
        let fake = FakeRunner()
        let store = WidgetDataStore(folder: dir, runner: fake.run)
        store.refreshPlugins(now: Date()); await settle(store)
        try FileManager.default.removeItem(at: dir.appendingPathComponent("b.5m.sh"))
        store.refreshPlugins(now: Date()); await settle(store)
        #expect(store.plugins.map(\.id) == ["a.5m.py".replacingOccurrences(of: ".py", with: ".sh")])
    }

    /// 几个插件同时跑：一个慢的不会拖住其他的
    @Test func runsPluginsConcurrently() async throws {
        let slow = SlowRunner()
        let store = WidgetDataStore(folder: try folder(["a.5m.sh", "b.5m.sh", "c.5m.sh"]), runner: slow.run)
        let t0 = Date()
        store.refreshPlugins(now: t0)
        for _ in 0..<100 where store.plugins.contains(where: \.loading) { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(Date().timeIntervalSince(t0) < 0.8)       // 串行要 0.9 秒
        #expect(slow.maxConcurrent >= 2)
        #expect(store.plugins.allSatisfy { $0.output != nil })
    }

    /// 上次的结果存盘：重开 App 后先显示旧数据，后台再刷新
    @Test func showsCachedOutputBeforeRerun() async throws {
        let dir = try folder(["a.5m.sh"])
        let cache = dir.appendingPathComponent("cache.json")
        let fake = FakeRunner()
        let first = WidgetDataStore(folder: dir, runner: fake.run, cacheURL: cache)
        first.refreshPlugins(now: Date()); await settle(first)
        #expect(FileManager.default.fileExists(atPath: cache.path))

        let fake2 = FakeRunner()
        fake2.fail = ["a.5m.sh"]
        let second = WidgetDataStore(folder: dir, runner: fake2.run, cacheURL: cache)
        second.refreshPlugins(now: Date())
        #expect(second.plugins.first?.output?.title == "a.5m.sh")    // 一打开就有
        await settle(second)
        #expect(second.plugins.first?.output?.title == "a.5m.sh")    // 刷新失败也不丢
    }

    @Test func staleAcrossMidnight() {
        let cal = Calendar.current
        let late = cal.date(bySettingHour: 23, minute: 59, second: 0, of: Date())!
        let after = late.addingTimeInterval(120)
        #expect(WidgetDataStore.isStale(updated: late, interval: 3600, now: after))
        #expect(!WidgetDataStore.isStale(updated: late, interval: 3600, now: late.addingTimeInterval(30)))
        #expect(WidgetDataStore.isStale(updated: nil, interval: 3600, now: late))
    }
}
