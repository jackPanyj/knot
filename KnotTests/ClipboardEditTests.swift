import Testing
import AppKit
import SwiftUI
@testable import Knot

/// 剪贴板历史里的文字可以直接改：⌘E 开始改，⌘↩ 保存并粘贴，⌘S 只保存，esc 不改
@MainActor
struct ClipboardEditTests {
    private func makeStore() throws -> ClipboardStore {
        try ClipboardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("knot-edit-\(UUID().uuidString)"))
    }
    private func snap(_ s: String? = nil, rtf: Data? = nil, png: Data? = nil, files: [String] = []) -> PasteboardSnapshot {
        PasteboardSnapshot(types: [], string: s, rtf: rtf, png: png, fileURLs: files.map { URL(fileURLWithPath: $0) }, sourceBundleID: nil)
    }
    private func at(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }
    private func all(_ s: ClipboardStore) throws -> [ClipboardItem] { try s.items(matching: "", limit: 100) }

    // MARK: 存储

    /// 改的是原来那条：不多出一条，排到最前面，按新内容能搜到、能去重
    @Test func editsInPlace() throws {
        let store = try makeStore()
        let a = try #require(try store.add(snap("会议在三点"), now: at(1)))
        try store.add(snap("别的"), now: at(2))
        let got = try #require(try store.updateText(a.id, to: "会议在四点", now: at(3)))
        #expect(got.id == a.id && got.text == "会议在四点" && got.kind == .text)
        #expect(try all(store).map(\.text) == ["会议在四点", "别的"])
        #expect(try store.items(matching: "四点", limit: 10).count == 1)
        try store.add(snap("会议在四点"), now: at(4))
        #expect(try all(store).count == 2)
        try store.add(snap("会议在三点"), now: at(5))
        #expect(try all(store).count == 3)
    }

    /// 带格式的改过后变成纯文字，格式文件一起删掉；没改就原样留着
    @Test func richTextBecomesPlainOnlyWhenChanged() throws {
        let store = try makeStore()
        let a = try #require(try store.add(snap("粗体", rtf: Data("rtf".utf8)), now: at(1)))
        let path = try #require(a.payloadPath)
        #expect(try store.updateText(a.id, to: "粗体", now: at(2))?.kind == .richText)
        #expect(FileManager.default.fileExists(atPath: path))
        let got = try #require(try store.updateText(a.id, to: "粗体字", now: at(3)))
        #expect(got.kind == .text && got.payloadPath == nil)
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    /// 改成和另一条一样：合成一条，置顶保留
    @Test func mergesWithSameText() throws {
        let store = try makeStore()
        let a = try #require(try store.add(snap("甲"), now: at(1)))
        let b = try #require(try store.add(snap("乙"), now: at(2)))
        try store.setPinned(a.id, true)
        let got = try #require(try store.updateText(a.id, to: "乙", now: at(3)))
        #expect(got.id == b.id && got.pinned)
        #expect(try all(store).map(\.text) == ["乙"])
    }

    /// 空内容、图片、文件都不改；改的时候那条已经被清掉了，就存成新的一条
    @Test func rejectsEmptyAndNonTextAndKeepsPrunedEdit() throws {
        let store = try makeStore()
        let a = try #require(try store.add(snap("甲"), now: at(1)))
        let img = try #require(try store.add(snap(png: Data([1, 2])), now: at(2)))
        #expect(try store.updateText(a.id, to: " \n ") == nil)
        #expect(try store.updateText(img.id, to: "x") == nil)
        #expect(try all(store).map(\.text) == ["", "甲"])
        try store.delete(a.id)
        #expect(try store.updateText(a.id, to: "甲改")?.text == "甲改")
        #expect(try all(store).count == 2)
    }

    // MARK: 面板

    private final class Log { var pasted: [String] = [], beeps = 0 }
    private func controller(_ store: ClipboardStore) -> (ClipboardPanelController, Log) {
        let c = ClipboardPanelController(store: store), log = Log()
        // 测试里不碰真的剪贴板，也不出声
        c.pasteItem = { item, _ in log.pasted.append(item.text) }
        c.beep = { log.beeps += 1 }
        c.model.reload()
        return (c, log)
    }
    private func key(_ code: UInt16, _ ch: String = "", _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code))
    }
    private func cmdE() throws -> NSEvent { try key(14, "e", .command) }
    private func cmdS() throws -> NSEvent { try key(1, "s", .command) }

    /// 打开时是全文（预览只显示前 2000 字）；esc 退回列表，什么都不改
    @Test func beginAndCancel() throws {
        let store = try makeStore(), long = String(repeating: "字", count: 3000)
        try store.add(snap(long))
        let (c, _) = controller(store)
        #expect(c.handle(try cmdE()))
        #expect(c.model.editing != nil && c.model.draft == long)
        c.model.draft = "改了"
        #expect(c.handle(try key(53)))
        #expect(c.model.editing == nil && c.model.draft.isEmpty)
        #expect(try all(store).map(\.text) == [long])
    }

    /// 改的时候，回车、方向键、Tab、⌘⌫、⌘1、⌘C 都归输入框
    @Test func keysGoToEditorWhileEditing() throws {
        let store = try makeStore()
        try store.add(snap("一"), now: at(1)); try store.add(snap("二"), now: at(2))
        let (c, log) = controller(store)
        #expect(c.handle(try cmdE()))
        for e in [try key(36, "\r"), try key(125), try key(126), try key(48, "\t"), try key(51, "\u{7f}", .command),
                  try key(18, "1", .command), try key(8, "c", .command), try key(35, "p", .command)] {
            #expect(!c.handle(e))
        }
        #expect(c.model.editing?.text == "二" && c.model.selected?.text == "二" && c.model.category == .all)
        #expect(log.pasted.isEmpty)
        #expect(try all(store).count == 2)
    }

    /// ⌘S 只保存：回到列表并选中这条；改完不符合当前搜索和类型，就清掉条件让它看得见
    @Test func saveKeepsItemVisible() throws {
        let store = try makeStore()
        try store.add(snap("https://a.com"), now: at(1)); try store.add(snap("别的"), now: at(2))
        let (c, log) = controller(store)
        c.model.category = .link
        c.model.query = "a.com"
        #expect(c.handle(try cmdE()))
        c.model.draft = "不是网址了"
        #expect(c.handle(try cmdS()))
        #expect(c.model.editing == nil && log.pasted.isEmpty)
        #expect(c.model.selected?.text == "不是网址了")
        #expect(c.model.items.count == 2 && c.model.query.isEmpty && c.model.category == .all)
    }

    @Test func saveAndPaste() throws {
        let store = try makeStore()
        try store.add(snap("三点"))
        let (c, log) = controller(store)
        #expect(c.handle(try cmdE()))
        c.model.draft = "四点"
        #expect(c.handle(try key(36, "\r", .command)))
        #expect(log.pasted == ["四点"] && c.model.editing == nil)
        #expect(try all(store).map(\.text) == ["四点"])
    }

    /// 图片、文件不能改；改成空的不保存，留在编辑里
    @Test func beepsWhenNotPossible() throws {
        let store = try makeStore()
        try store.add(snap("甲"), now: at(1)); try store.add(snap(files: ["/tmp/a.txt"]), now: at(2)); try store.add(snap(png: Data([1])), now: at(3))
        let (c, log) = controller(store)
        for n in 1...2 {
            #expect(c.handle(try cmdE()))
            #expect(c.model.editing == nil && log.beeps == n)
            c.model.move(1)
        }
        #expect(c.handle(try cmdE()))
        c.model.draft = "  "
        #expect(c.handle(try cmdS()))
        #expect(c.model.editing != nil && log.beeps == 3)
        #expect(try all(store).contains { $0.text == "甲" })
    }

    /// 改到一半去别的 App 看一眼，窗口不关；改完恢复成失焦就关。关掉窗口就不再是编辑状态
    @Test func panelStaysOpenWhileEditing() throws {
        let store = try makeStore()
        try store.add(snap("甲"))
        let (c, _) = controller(store)
        let p = c.makePanel()
        #expect(p.closesOnResignKey)
        #expect(c.handle(try cmdE()))
        #expect(!p.closesOnResignKey)
        #expect(c.handle(try key(53)))
        #expect(p.closesOnResignKey)
        #expect(c.handle(try cmdE()))
        p.close()
        #expect(c.model.editing == nil && p.closesOnResignKey)
    }

    // MARK: 输入框

    private func find<T: NSView>(_ v: NSView?, _ t: T.Type) -> T? {
        guard let v else { return nil }
        if let hit = v as? T { return hit }
        for s in v.subviews { if let hit = find(s, t) { return hit } }
        return nil
    }

    /// 出现就有焦点、光标在末尾；引号和减号原样输入；能撤销；存的是输入框里的内容；改完光标回到搜索框
    @Test func editorTypesPlainText() async throws {
        let store = try makeStore()
        try store.add(snap("echo "))
        let (c, _) = controller(store)
        let p = c.makePanel()   // 不显示出来
        p.contentView?.layoutSubtreeIfNeeded()
        #expect(c.handle(try cmdE()))
        try await Task.sleep(for: .milliseconds(100))
        p.contentView?.layoutSubtreeIfNeeded()
        let tv = try #require(p.firstResponder as? NSTextView)
        #expect(!tv.isFieldEditor && tv.string == "echo " && tv.selectedRange().location == 5)
        for ch in ["\"", "a", "\"", " ", "-", "-", "x"] { tv.insertText(ch, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        #expect(c.model.draft == "echo \"a\" --x")
        tv.undoManager?.undo()
        #expect(c.model.draft == tv.string && tv.string != "echo \"a\" --x")
        tv.undoManager?.redo()
        #expect(c.model.draft == "echo \"a\" --x")
        #expect(c.handle(try cmdS()))
        #expect(try all(store).map(\.text) == ["echo \"a\" --x"])
        try await Task.sleep(for: .milliseconds(200))
        p.contentView?.layoutSubtreeIfNeeded()
        #expect(tv.string.isEmpty)
        #expect((p.firstResponder as? NSTextView)?.isFieldEditor == true)
        p.close()
    }
}
