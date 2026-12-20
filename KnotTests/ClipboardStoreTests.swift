import Testing
import Foundation
@testable import Knot

struct ClipboardStoreTests {
    private func makeStore() throws -> (ClipboardStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-store-\(UUID().uuidString)")
        return (try ClipboardStore(directory: dir), dir)
    }

    private func text(_ s: String) -> PasteboardSnapshot {
        PasteboardSnapshot(types: ["public.utf8-plain-text"], string: s, rtf: nil, png: nil, fileURLs: [], sourceBundleID: nil)
    }

    @Test func duplicateMovesToTopInsteadOfInserting() throws {
        let (store, _) = try makeStore()
        let first = try #require(try store.add(text("a"), now: Date(timeIntervalSince1970: 100)))
        _ = try store.add(text("b"), now: Date(timeIntervalSince1970: 200))
        _ = try store.add(text("a"), now: Date(timeIntervalSince1970: 300))
        let items = try store.items(matching: "", limit: 10)
        #expect(items.map(\.text) == ["a", "b"])
        #expect(items[0].id == first.id)
        #expect(items[0].lastUsedAt == Date(timeIntervalSince1970: 300))
    }

    @Test func searchMatchesSubstringCaseInsensitive() throws {
        let (store, _) = try makeStore()
        _ = try store.add(text("Hello World"))
        _ = try store.add(text("other"))
        #expect(try store.items(matching: "world", limit: 10).map(\.text) == ["Hello World"])
    }

    @Test func pruneKeepsPinned() throws {
        let (store, _) = try makeStore()
        let pinned = try #require(try store.add(text("pinned"), now: Date(timeIntervalSince1970: 1)))
        try store.setPinned(pinned.id, true)
        for i in 0..<1001 { _ = try store.add(text("t\(i)"), now: Date(timeIntervalSince1970: Double(10 + i))) }
        try store.prune(maxItems: 1000, maxAge: 1e9, now: Date(timeIntervalSince1970: 2000))
        let items = try store.items(matching: "", limit: 5000)
        #expect(items.count == 1001)
        #expect(items.contains { $0.text == "pinned" })
        #expect(!items.contains { $0.text == "t0" })
    }

    @Test func pruneDropsOlderThanMaxAge() throws {
        let (store, _) = try makeStore()
        _ = try store.add(text("old"), now: Date(timeIntervalSince1970: 0))
        _ = try store.add(text("new"), now: Date(timeIntervalSince1970: 90))
        try store.prune(maxItems: 1000, maxAge: 50, now: Date(timeIntervalSince1970: 100))
        #expect(try store.items(matching: "", limit: 10).map(\.text) == ["new"])
    }

    @Test func longTextTruncated() throws {
        let (store, _) = try makeStore()
        let long = String(repeating: "x", count: 2 * 1_048_576)
        let item = try #require(try store.add(text(long)))
        #expect(item.text.utf8.count <= ClipboardStore.maxTextBytes)
        #expect(try store.items(matching: "", limit: 1)[0].text.utf8.count <= ClipboardStore.maxTextBytes)
    }

    @Test func imageStoredAsFile() throws {
        let (store, _) = try makeStore()
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        let snap = PasteboardSnapshot(types: ["public.png"], string: nil, rtf: nil, png: png, fileURLs: [], sourceBundleID: nil)
        let item = try #require(try store.add(snap))
        #expect(item.kind == .image)
        let path = try #require(item.payloadPath)
        #expect(FileManager.default.contents(atPath: path) == png)
    }

    @Test func deleteRemovesPayloadFile() throws {
        let (store, _) = try makeStore()
        let snap = PasteboardSnapshot(types: ["public.png"], string: nil, rtf: nil, png: Data([1, 2, 3]), fileURLs: [], sourceBundleID: nil)
        let item = try #require(try store.add(snap))
        try store.delete(item.id)
        #expect(!FileManager.default.fileExists(atPath: try #require(item.payloadPath)))
        #expect(try store.items(matching: "", limit: 10).isEmpty)
    }

    @Test func filesKindKeepsURLs() throws {
        let (store, _) = try makeStore()
        let urls = [URL(fileURLWithPath: "/tmp/a.txt"), URL(fileURLWithPath: "/tmp/b.txt")]
        let snap = PasteboardSnapshot(types: ["public.file-url"], string: nil, rtf: nil, png: nil, fileURLs: urls, sourceBundleID: nil)
        let item = try #require(try store.add(snap))
        #expect(item.kind == .files)
        #expect(try store.items(matching: "b.txt", limit: 10).first?.fileURLs == urls)
    }

    @Test func clearAllKeepsNothing() throws {
        let (store, _) = try makeStore()
        _ = try store.add(text("a"))
        try store.clearAll()
        #expect(try store.items(matching: "", limit: 10).isEmpty)
    }
}

/// 剪贴板列表里整条是网址的显示链接图标
struct ClipboardLinkIconTests {
    @Test func detectsLinks() {
        #expect(ClipboardPanelView.isLink("https://github.com/jackPanyj/knot"))
        #expect(ClipboardPanelView.isLink("  http://a.com/x?y=1\n"))
        #expect(!ClipboardPanelView.isLink("看这个 https://a.com"))
        #expect(!ClipboardPanelView.isLink("knot://scan-qr"))
        #expect(!ClipboardPanelView.isLink("hello"))
    }
}
