import Testing
import Foundation
@testable import Knot

/// 跑仓库 examples/widgets 里的示例插件（联网的换成假数据）
struct DefaultPluginTests {
    /// 示例插件在仓库的 examples/widgets，不随 App 安装
    private var examples: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("examples/widgets") }

    private func tmp() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-def-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 仓库里只放通用示例；App 里只带插件写法说明，新用户不会被装上任何脚本
    @Test func examplesAreGenericAndAppBundlesOnlyReadme() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: examples.path).sorted()
        #expect(names == ["10-hello.1m.sh", "20-time-progress.1h.py", "30-btc.10m.py"])
        let app = try #require(PluginInstaller.bundledDefaults)
        #expect(try FileManager.default.contentsOfDirectory(atPath: app.path) == ["README.md"])
    }

    @Test func helloPlugin() async throws {
        let out = try await PluginRunner.run(PluginFile(url: examples.appendingPathComponent("10-hello.1m.sh")))
        #expect(out.title == "现在几点")
        let text = try #require(out.pages.first?.stat?.text)
        #expect(text.range(of: #"^\d{2}:\d{2}$"#, options: .regularExpression) != nil)
    }

    /// 2026-12-14 是周一，中午 12 点
    @Test func timeProgressPlugin() async throws {
        let out = try await PluginRunner.run(PluginFile(url: examples.appendingPathComponent("20-time-progress.1h.py")),
                                             extraEnvironment: ["KNOT_NOW": "2026-12-14T12:00:00"])
        let rows = try #require(out.pages.first?.rows)
        #expect(rows.map(\.label) == ["今天", "本周", "本月", "今年"])
        #expect(rows.map(\.value) == ["50%", "7%", "44%", "95%"])
        #expect(abs((rows[0].progress ?? 0) - 0.5) < 0.001)
        #expect(out.pages.first?.value == "今年 95%")
    }

    @Test func btcPlugin() async throws {
        let dir = try tmp()
        let day: Double = 86_400_000
        let t0 = 1_765_670_400_000.0   // 2025-12-14 00:00 UTC
        let resp = #"{"prices":[[\#(t0),98000],[\#(t0 + day / 2),99000],[\#(t0 + day),100000],[\#(t0 + day * 2),102000]]}"#
        let file = dir.appendingPathComponent("resp.json")
        try resp.write(to: file, atomically: true, encoding: .utf8)
        let out = try await PluginRunner.run(PluginFile(url: examples.appendingPathComponent("30-btc.10m.py")),
                                             extraEnvironment: ["KNOT_BTC_RESPONSE": file.path, "TZ": "UTC"])
        #expect(out.pages.map(\.title) == ["BTC", "BTC 走势"])
        #expect(out.pages[0].stat?.text == "$102,000")
        #expect(out.pages[0].stat?.subtitle == "较昨天 +2.0%")
        #expect(out.pages[1].chart?.points.map(\.value) == [99000, 100000, 102000])   // 每天取最后一个价
        let items = try #require(out.detail?.items)
        #expect(items.first?.value == "$102,000")
        #expect(items.count == 3)
    }

    @Test func btcPluginExplainsApiError() async throws {
        let dir = try tmp()
        let file = dir.appendingPathComponent("resp.json")
        try #"{"status":{"error_message":"rate limited"}}"#.write(to: file, atomically: true, encoding: .utf8)
        await #expect {
            _ = try await PluginRunner.run(PluginFile(url: examples.appendingPathComponent("30-btc.10m.py")),
                                           extraEnvironment: ["KNOT_BTC_RESPONSE": file.path])
        } throws: { $0.localizedDescription == "CoinGecko：rate limited" }
    }
}

struct PluginInstallerTests {
    @Test func installsDefaultsOnceIntoEmptyFolder() throws {
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("jt-src-\(UUID().uuidString)")
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("jt-dst-\(UUID().uuidString)/widgets")
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try "print(1)".write(to: src.appendingPathComponent("a.5m.py"), atomically: true, encoding: .utf8)
        try "doc".write(to: src.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

        #expect(try PluginInstaller.installDefaultsIfNeeded(into: dst, from: src))
        #expect(FileManager.default.isExecutableFile(atPath: dst.appendingPathComponent("a.5m.py").path))
        #expect(FileManager.default.fileExists(atPath: dst.appendingPathComponent("README.md").path))

        // 用户删掉了某个插件：不再装回来
        try FileManager.default.removeItem(at: dst.appendingPathComponent("a.5m.py"))
        #expect(try !PluginInstaller.installDefaultsIfNeeded(into: dst, from: src))
        #expect(!FileManager.default.fileExists(atPath: dst.appendingPathComponent("a.5m.py").path))
    }
}
