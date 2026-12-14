import Testing
import Foundation
@testable import Knot

struct PluginFileTests {
    @Test func intervalFromFileName() {
        #expect(PluginFile.interval(of: "ai-usage.5m.py") == 300)
        #expect(PluginFile.interval(of: "manic.30m.py") == 1800)
        #expect(PluginFile.interval(of: "x.10s.sh") == 10)
        #expect(PluginFile.interval(of: "x.2h.sh") == 7200)
        #expect(PluginFile.interval(of: "x.1d.js") == 86_400)
        #expect(PluginFile.interval(of: "plain.sh") == 300)
        #expect(PluginFile.interval(of: "x.0s.sh") == 10) // 最短 10 秒
    }

    @Test func discoverySkipsNonPlugins() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-plugins-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in ["b.5m.sh", "a.1m.py", "README.md", ".hidden.sh", "_off.sh", "data.json", "notes.txt", "c.js"] {
            try "echo".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        #expect(PluginFile.discover(in: dir).map(\.name) == ["a.1m.py", "b.5m.sh", "c.js"])
    }

    @Test func launchCommandByExtensionWhenNotExecutable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-plugins-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let py = dir.appendingPathComponent("a.py")
        try "print(1)".write(to: py, atomically: true, encoding: .utf8)
        #expect(PluginFile(url: py).command == ["/usr/bin/env", "python3", py.path])
        let sh = dir.appendingPathComponent("b.sh")
        try "echo".write(to: sh, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sh.path)
        #expect(PluginFile(url: sh).command == [sh.path])
    }
}

struct PluginOutputTests {
    @Test func decodesChartPagesAndDetail() throws {
        let json = """
        {"title":"AI 花费","icon":"sparkles","tint":"orange",
         "pages":[{"title":"花费","value":"今 $17","chart":{"points":[{"label":"2026-12-13","value":143},{"label":"2026-12-14","value":17.2,"display":"$17.20"}],"average":true,"unit":"$"}},
                  {"title":"Tokens","icon":"circle","tint":"#3B82F6","stat":{"text":"3070 万","subtitle":"今天"}},
                  {"title":"系统","rows":[{"label":"磁盘","value":"115G","progress":0.75,"tint":"green"}]}],
         "detail":{"items":[{"title":"12-14","subtitle":"周一","value":"$17","tint":"red",
                    "stats":[{"title":"花费","value":"$17","sub":"较日均 -80%"}],
                    "table":{"columns":["模型","花费"],"rows":[["opus","$12"]]},"note":"按 API 价估算"}]},
         "open":"https://example.com"}
        """
        let out = try PluginOutput.decode(Data(json.utf8))
        #expect(out.title == "AI 花费")
        #expect(out.pages.count == 3)
        #expect(out.pages[0].chart?.points.last?.display == "$17.20")
        #expect(out.pages[0].icon == nil) // 页没写就用卡片的
        #expect(out.pages[1].stat?.text == "3070 万")
        #expect(out.pages[2].rows?.first?.progress == 0.75)
        #expect(out.detail?.items.first?.table?.rows == [["opus", "$12"]])
        #expect(out.open == URL(string: "https://example.com"))
    }

    @Test func topLevelSinglePageShorthand() throws {
        let out = try PluginOutput.decode(Data(#"{"title":"Hello","value":"42","stat":{"text":"42"}}"#.utf8))
        #expect(out.pages.count == 1)
        #expect(out.pages[0].title == "Hello")
        #expect(out.pages[0].value == "42")
    }

    @Test func badJSONExplainsWhat() {
        #expect(throws: (any Error).self) { try PluginOutput.decode(Data("not json".utf8)) }
        #expect(throws: (any Error).self) { try PluginOutput.decode(Data(#"{"pages":[]}"#.utf8)) } // 没有 title
    }

    @Test func colors() {
        #expect(PluginColor.parse("orange") != nil)
        #expect(PluginColor.parse("#3B82F6") != nil)
        #expect(PluginColor.parse("#xyz") == nil)
        #expect(PluginColor.parse(nil) == nil)
    }
}
