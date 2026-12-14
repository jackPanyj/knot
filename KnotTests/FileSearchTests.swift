import Testing
import Foundation
@testable import Knot

struct PathQueryTests {
    /// 临时目录：docs/、Downloads/、demo.png、demo-2.png、.hidden
    private func tree() throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("knot-path-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("Downloads"), withIntermediateDirectories: true)
        for f in ["demo.png", "demo-2.png", ".hidden"] { fm.createFile(atPath: root.appendingPathComponent(f).path, contents: Data()) }
        return root.resolvingSymlinksInPath()
    }

    @Test func detectsPaths() {
        #expect(PathQuery.isPath("/tmp"))
        #expect(PathQuery.isPath("~/Downloads"))
        #expect(!PathQuery.isPath("compare.png"))
        #expect(!PathQuery.isPath("12/3"))
    }

    /// 路径本身存在就排第一，后面是同目录下以最后一段开头的（不分大小写、不含隐藏文件）
    @Test func exactFirstThenCompletions() throws {
        let r = try tree()
        let hits = PathQuery.hits(r.path + "/demo", home: "/nonexistent")
        #expect(hits.map(\.url.lastPathComponent) == ["demo-2.png", "demo.png"])
        let exact = PathQuery.hits(r.path + "/demo.png", home: "/nonexistent")
        #expect(exact.first?.url.lastPathComponent == "demo.png")
        #expect(exact.first?.isDirectory == false)
        #expect(PathQuery.hits(r.path + "/D", home: "/x").map(\.url.lastPathComponent) == ["Downloads"])
        #expect(PathQuery.hits(r.path + "/do", home: "/x").map(\.url.lastPathComponent) == ["docs", "Downloads"])
    }

    /// 以 / 结尾列出目录里的东西，自己排第一
    @Test func trailingSlashListsDirectory() throws {
        let r = try tree()
        let hits = PathQuery.hits(r.path + "/", home: "/x")
        #expect(hits.first?.url.path == r.path)
        #expect(hits.first?.isDirectory == true)
        #expect(Set(hits.dropFirst().map(\.url.lastPathComponent)) == ["docs", "Downloads", "demo.png", "demo-2.png"])
        #expect(PathQuery.hits(r.path + "/.h", home: "/x").map(\.url.lastPathComponent) == [".hidden"])   // 自己打了点才列隐藏的
    }

    @Test func tildeExpandsAndCompletionKeepsIt() throws {
        let r = try tree()
        let hits = PathQuery.hits("~/Dow", home: r.path)
        let d = try #require(hits.first)
        #expect(d.url.lastPathComponent == "Downloads")
        #expect(PathQuery.completion(for: d, query: "~/Dow", home: r.path) == "~/Downloads/")
        let f = try #require(PathQuery.hits(r.path + "/demo.p", home: "/x").first)
        #expect(PathQuery.completion(for: f, query: r.path + "/demo.p", home: "/x") == r.path + "/demo.png")
    }

    @Test func missingPathGivesNothing() {
        #expect(PathQuery.hits("/definitely/not/here/x", home: "/x").isEmpty)
    }
}

struct SpotlightFilterTests {
    @Test func skipsNoise() {
        #expect(SpotlightSearch.keep("/Users/a/Downloads/compare.png"))
        #expect(!SpotlightSearch.keep("/Users/a/Library/Caches/x.png"))
        #expect(!SpotlightSearch.keep("/Users/a/code/app/node_modules/x/compare.png"))
        #expect(!SpotlightSearch.keep("/Users/a/.Trash/compare.png"))
        #expect(!SpotlightSearch.keep("/Users/a/code/.git/objects/x"))
    }
}

@MainActor
struct LauncherFileTests {
    private func vm() -> LauncherViewModel {
        LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-file-\(UUID().uuidString)")!))
    }

    /// 输入路径：只列文件，不出问 AI、翻译
    @Test func pathQueryShowsOnlyFiles() {
        let m = vm()
        m.query = NSTemporaryDirectory()
        #expect(!m.items.isEmpty)
        #expect(m.items.allSatisfy { if case .file = $0 { true } else { false } })
    }

    /// 按文件名搜：结果晚到也插在问 AI 前面；过时的结果（查询已经变了）丢掉
    @Test func spotlightResultsArriveLater() {
        let m = vm()
        var pending: [(String, ([FileHit]) -> Void)] = []
        m.fileSearch = { q, done in pending.append((q, done)) }
        m.query = "compare"
        #expect(pending.map(\.0) == ["compare"])
        let hit = FileHit(url: URL(fileURLWithPath: "/Users/a/Downloads/compare.png"), isDirectory: false)
        m.query = "compar"
        pending[0].1([hit])                       // 旧查询的结果：丢掉
        #expect(!m.items.contains { if case .file = $0 { true } else { false } })
        pending[1].1([hit])
        let kinds = m.items.map { item -> String in
            switch item { case .file: "file"; case .askAI: "ai"; case .translate: "tr"; default: "other" }
        }
        #expect(kinds.firstIndex(of: "file")! < kinds.firstIndex(of: "ai")!)
    }

    @Test func singleCharacterDoesNotSearchFiles() {
        let m = vm()
        var calls = 0
        m.fileSearch = { _, _ in calls += 1 }
        m.query = "c"
        #expect(calls == 0)
    }
}
