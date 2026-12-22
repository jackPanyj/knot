import Testing
import AppKit
import SwiftUI
@testable import Knot

/// 剪贴板历史按类型过滤：全部 / 文字 / 链接 / 图片 / 文件
@MainActor
struct ClipboardCategoryTests {
    private func makeStore() throws -> ClipboardStore {
        try ClipboardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("knot-category-\(UUID().uuidString)"))
    }
    private func snap(_ s: String? = nil, rtf: Data? = nil, png: Data? = nil, files: [String] = []) -> PasteboardSnapshot {
        PasteboardSnapshot(types: [], string: s, rtf: rtf, png: png, fileURLs: files.map { URL(fileURLWithPath: $0) }, sourceBundleID: nil)
    }
    /// 每种一条，越往后越新
    private func seeded() throws -> ClipboardStore {
        let store = try makeStore()
        try store.add(snap("纯文字"), now: Date(timeIntervalSince1970: 1))
        try store.add(snap("带格式", rtf: Data("rtf".utf8)), now: Date(timeIntervalSince1970: 2))
        try store.add(snap("https://a.com/x"), now: Date(timeIntervalSince1970: 3))
        try store.add(snap("https://b.com", rtf: Data("rtf".utf8)), now: Date(timeIntervalSince1970: 4))
        try store.add(snap(png: Data([1, 2, 3])), now: Date(timeIntervalSince1970: 5))
        try store.add(snap(files: ["/tmp/https.txt"]), now: Date(timeIntervalSince1970: 6))
        return store
    }

    @Test func filtersByCategory() throws {
        let store = try seeded()
        func texts(_ c: ClipboardCategory) throws -> [String] { try store.items(matching: "", category: c, limit: 10).map(\.text) }
        #expect(try texts(.all).count == 6)
        #expect(try texts(.text) == ["带格式", "纯文字"])
        #expect(try texts(.link) == ["https://b.com", "https://a.com/x"])
        #expect(try store.items(matching: "", category: .image, limit: 10).map(\.kind) == [.image])
        #expect(try texts(.files) == ["/tmp/https.txt"])
    }

    /// 先过滤再取前几条：很久以前的图片也要找得到
    @Test func filterRunsBeforeLimit() throws {
        let store = try makeStore()
        try store.add(snap(png: Data([1])), now: Date(timeIntervalSince1970: 1))
        try store.add(snap("https://old.com"), now: Date(timeIntervalSince1970: 2))
        for i in 0..<10 { try store.add(snap("文字 \(i)"), now: Date(timeIntervalSince1970: Double(10 + i))) }
        #expect(try store.items(matching: "", category: .image, limit: 3).count == 1)
        #expect(try store.items(matching: "", category: .link, limit: 3).map(\.text) == ["https://old.com"])
    }

    @Test func combinesWithSearch() throws {
        let store = try seeded()
        #expect(try store.items(matching: "a.com", category: .link, limit: 10).map(\.text) == ["https://a.com/x"])
        #expect(try store.items(matching: "a.com", category: .text, limit: 10).isEmpty)
        #expect(try store.items(matching: "https", category: .files, limit: 10).count == 1)
    }

    /// 过滤和列表图标用同一套判断：显示链接图标的，一定在「链接」里
    @Test func matchesItemCategory() throws {
        let store = try makeStore()
        for s in ["http://a.com", "  https://a.com/?q=中文 \n", "HTTPS://A.COM", "https://", "看 https://a.com", "https://a.com b", "ftp://a.com", "https://a.com/" + String(repeating: "x", count: 9000)] { try store.add(snap(s)) }
        for c in [ClipboardCategory.text, .link] {
            let got = try store.items(matching: "", category: c, limit: 100)
            #expect(!got.isEmpty)
            #expect(got.allSatisfy { $0.category == c })
        }
        let n = try store.items(matching: "", category: .text, limit: 100).count + store.items(matching: "", category: .link, limit: 100).count
        #expect(n == 8)
    }

    /// 换类型后选中第一条，直接回车就能粘贴
    @Test func switchingSelectsFirst() throws {
        let model = ClipboardPanelModel(store: try seeded())
        model.reload()
        model.move(3)
        model.category = .link
        #expect(model.items.count == 2)
        #expect(model.selected?.text == "https://b.com")
        model.category = .all
        #expect(model.selectedID == model.items.first?.id)
    }

    private func tab(shift: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0, windowNumber: 0, context: nil,
                                      characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
    }

    /// Tab 往后换、⇧Tab 往前换，到头绕回来
    @Test func tabCycles() throws {
        let c = ClipboardPanelController(store: try seeded())
        #expect(c.handle(try tab()))
        #expect(c.model.category == .text)
        #expect(c.handle(try tab(shift: true)))
        #expect(c.model.category == .all)
        #expect(c.handle(try tab(shift: true)))
        #expect(c.model.category == .files)
        #expect(c.handle(try tab()))
        #expect(c.model.category == .all)
    }
}
