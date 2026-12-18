import Testing
import Foundation
import Carbon.HIToolbox
@testable import Knot

/// 脚本（~/.config/knot/init.js）：启动时执行一遍，knot.hotkey 注册快捷键，按下时回调脚本里的函数
@MainActor
struct ScriptEngineTests {
    /// 记下脚本做了什么，不碰真实的快捷键和窗口
    final class Recorder {
        var hotkeys: [(KeyCombo, () -> Void)] = []
        var unregistered = 0
        var opened: [(String, ScriptPlacement?)] = []
        var moved: [ScriptPlacement] = []
        var alerts: [String] = []
        var logs: [String] = []
        var modifierHandler: (@MainActor (ModifierRelease) -> Void)?
        var modifierStops = 0
        var clipboardHandler: (@MainActor () -> Void)?
        var clipboardStops = 0
        var strokes: [KeyCombo] = []
        var canPaste = true
        var pastes: Int { strokes.filter { $0 == KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey)) }.count }
        var canWatchModifiers = true
        var front = "com.cmuxterm.app"
    }

    private func engine(_ r: Recorder, reserved: [KeyCombo: String] = [:]) -> ScriptEngine {
        var actions = ScriptActions()
        actions.openApp = { r.opened.append(($0, $1)); return true }
        actions.moveWindow = { r.moved.append($0) }
        actions.alert = { r.alerts.append($0) }
        actions.log = { r.logs.append($0) }
        actions.startModifierWatch = { r.modifierHandler = $0; return r.canWatchModifiers }
        actions.stopModifierWatch = { r.modifierStops += 1; r.modifierHandler = nil }
        actions.startClipboardWatch = { r.clipboardHandler = $0 }
        actions.stopClipboardWatch = { r.clipboardStops += 1; r.clipboardHandler = nil }
        actions.keystroke = { r.strokes.append($0); return r.canPaste }
        actions.frontApp = { r.front }
        return ScriptEngine(actions: actions,
                            register: { combo, _, handler in r.hotkeys.append((combo, handler)); return true },
                            unregisterAll: { r.unregistered += 1; r.hotkeys = [] },
                            reserved: { reserved })
    }

    private let hyper = UInt32(cmdKey | optionKey | controlKey | shiftKey)

    // MARK: 快捷键写法

    @Test func parsesKeyCombos() {
        #expect(KeyCombo.parse(modifiers: ["cmd", "alt", "ctrl", "shift"], key: "L") == KeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: hyper))
        #expect(KeyCombo.parse(modifiers: ["hyper"], key: "l") == KeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: hyper))
        #expect(KeyCombo.parse(modifiers: ["command", "option"], key: "space") == KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey | optionKey)))
        #expect(KeyCombo.parse(modifiers: ["⌃", "⌘"], key: "left") == KeyCombo(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(controlKey | cmdKey)))
        #expect(KeyCombo.parse(modifiers: ["ctrl"], key: "1") == KeyCombo(keyCode: UInt32(kVK_ANSI_1), modifiers: UInt32(controlKey)))
        #expect(KeyCombo.parse(modifiers: [], key: "f5") == KeyCombo(keyCode: UInt32(kVK_F5), modifiers: 0))
        // 不带修饰键的普通键、不认识的键名、不认识的修饰键：都不行
        #expect(KeyCombo.parse(modifiers: [], key: "a") == nil)
        #expect(KeyCombo.parse(modifiers: ["cmd"], key: "nope") == nil)
        #expect(KeyCombo.parse(modifiers: ["super"], key: "a") == nil)
    }

    // MARK: 执行脚本

    @Test func registersHotkeysAndRunsCallbacks() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: """
        const hyper = ["cmd", "alt", "ctrl", "shift"]
        knot.hotkey(hyper, "L", () => knot.openApp("com.tdesktop.Telegram", { at: "topRight", width: 0.5, height: 0.5 }))
        knot.hotkey("hyper", "K", () => knot.openApp("Slack"))
        """)
        #expect(e.error == nil)
        #expect(e.hotkeyCount == 2)
        #expect(r.hotkeys.map(\.0) == [KeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: hyper), KeyCombo(keyCode: UInt32(kVK_ANSI_K), modifiers: hyper)])
        r.hotkeys[0].1()
        #expect(r.opened.first?.0 == "com.tdesktop.Telegram")
        #expect(r.opened.first?.1 == ScriptPlacement(anchor: .topRight, width: 0.5, height: 0.5))
        r.hotkeys[1].1()
        #expect(r.opened.last?.0 == "Slack")
        #expect(r.opened.last?.1 == nil)
    }

    @Test func moveWindowAlertAndLog() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: """
        knot.hotkey(["ctrl", "alt"], "left", () => knot.moveWindow({ at: "left" }))
        knot.alert("loaded")
        knot.log("hello")
        """)
        #expect(e.error == nil)
        r.hotkeys[0].1()
        // left / right 默认占满高度
        #expect(r.moved == [ScriptPlacement(anchor: .left, width: 0.5, height: 1)])
        #expect(r.alerts == ["loaded"])
        #expect(r.logs == ["hello"])
    }

    /// 语法错误：报出行号，什么都不注册
    @Test func reportsSyntaxErrorWithLine() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.log('ok')\nknot.hotkey(\n")
        #expect(e.error?.contains("init.js:") == true)
        #expect(e.hotkeyCount == 0)
        #expect(r.hotkeys.isEmpty)
    }

    /// 回调里出错不崩，记下错误
    @Test func callbackErrorIsRecorded() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.hotkey(['cmd','alt'], 'j', () => { undefinedThing() })")
        #expect(e.error == nil)
        r.hotkeys[0].1()
        #expect(e.error?.contains("undefinedThing") == true)
    }

    /// 写错的快捷键、不认识的位置：报错，脚本其余部分照常
    @Test func badArgumentsReportErrors() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: """
        knot.hotkey(["cmd"], "nope", () => {})
        knot.hotkey(["cmd", "alt"], "j", () => knot.moveWindow({ at: "middle" }))
        """)
        #expect(e.error?.contains("nope") == true)
        #expect(e.hotkeyCount == 1)
        r.hotkeys[0].1()
        #expect(r.moved.isEmpty)
        #expect(e.error?.contains("middle") == true)
    }

    /// 和 Knot 自己的快捷键撞了：不注册（否则两边都会触发），并说明撞了谁
    @Test func skipsKnotReservedCombos() {
        let r = Recorder()
        let capture = AppSettings.defaultHotkeys[.capture]!
        let e = engine(r, reserved: [capture: HotkeyAction.capture.title])
        e.load(source: "knot.hotkey(['ctrl','cmd'], 'a', () => {})")
        #expect(r.hotkeys.isEmpty)
        #expect(e.error?.contains(HotkeyAction.capture.title) == true)
    }

    /// 重新加载：先注销上一版注册的快捷键
    @Test func reloadUnregistersPrevious() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.hotkey('hyper', 'L', () => {})")
        e.load(source: "knot.hotkey('hyper', 'M', () => {})")
        #expect(r.unregistered == 2)
        #expect(r.hotkeys.count == 1)
        #expect(e.hotkeyCount == 1)
    }

    /// 没有脚本文件：什么都不做，也不算错
    @Test func missingFileIsFine() {
        let r = Recorder()
        let e = engine(r)
        e.loadFile(at: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("no-such-\(UUID().uuidString).js"))
        #expect(e.error == nil)
        #expect(e.hotkeyCount == 0)
        #expect(!e.fileExists)
    }

    /// 新建脚本的模板本身要能跑（例子都注释掉了，不注册任何快捷键）
    @Test func templateRunsClean() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: ScriptEngine.template)
        #expect(e.error == nil)
        #expect(e.hotkeyCount == 0)
    }

    // MARK: 单独按修饰键 / 剪贴板 / 粘贴

    /// knot.onModifier：只把对应那个键的松开交给脚本，带按住时长和是否单独按
    @Test func onModifierCallsBackWithRelease() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: """
        knot.onModifier("rightCmd", e => knot.log(`cmd ${e.held} ${e.alone}`))
        knot.onModifier("rightOption", e => knot.log("opt"))
        """)
        #expect(e.error == nil)
        #expect(r.modifierHandler != nil)
        r.modifierHandler?(ModifierRelease(key: .rightCommand, held: 0.5, alone: true))
        r.modifierHandler?(ModifierRelease(key: .leftCommand, held: 0.5, alone: true))
        #expect(r.logs == ["cmd 0.5 true"])
    }

    @Test func onModifierRejectsUnknownKey() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.onModifier('cmd', () => {})")
        #expect(e.error?.contains("cmd") == true)
        #expect(r.modifierHandler == nil)
    }

    /// 没有辅助功能权限，监听开不起来：报错说明原因
    @Test func onModifierReportsMissingPermission() {
        let r = Recorder()
        r.canWatchModifiers = false
        let e = engine(r)
        e.load(source: "knot.onModifier('rightCmd', () => {})")
        #expect(e.error != nil)
    }

    /// knot.onClipboardChange：只给当时最前面的 App，不给剪贴板内容
    @Test func onClipboardChangeGivesFrontApp() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.onClipboardChange(c => knot.log(`${c.app} ${c.text}`))")
        #expect(e.error == nil)
        r.clipboardHandler?()
        #expect(r.logs == ["com.cmuxterm.app undefined"])
    }

    @Test func pasteAndFrontApp() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.log(String(knot.paste())); knot.log(knot.frontApp())")
        #expect(r.pastes == 1)
        #expect(r.logs == ["true", "com.cmuxterm.app"])
        r.canPaste = false
        e.load(source: "knot.paste()")
        #expect(e.error != nil)
    }

    /// 自动粘贴的例子：单独按住右 ⌘ 再松开后，剪贴板变了而且最前面是终端，才粘贴一次
    @Test func quickWriteTerminalPasteRecipe() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: """
        const terminals = ["com.cmuxterm.app"]
        let armedUntil = 0
        knot.onModifier("rightCmd", e => { if (e.alone && e.held > 0.3) armedUntil = Date.now() + 8000 })
        knot.onClipboardChange(c => {
          if (Date.now() > armedUntil) return
          armedUntil = 0
          if (terminals.includes(c.app)) knot.paste()
        })
        """)
        #expect(e.error == nil)
        r.clipboardHandler?()                                   // 没按过右 ⌘：不粘贴
        r.modifierHandler?(ModifierRelease(key: .rightCommand, held: 0.1, alone: true))
        r.clipboardHandler?()                                   // 按得太短：不粘贴
        r.modifierHandler?(ModifierRelease(key: .rightCommand, held: 2, alone: false))
        r.clipboardHandler?()                                   // 夹了别的键（右 ⌘C）：不粘贴
        #expect(r.pastes == 0)
        r.modifierHandler?(ModifierRelease(key: .rightCommand, held: 2, alone: true))
        r.clipboardHandler?()
        r.clipboardHandler?()                                   // 只粘贴一次
        #expect(r.pastes == 1)
        r.front = "com.apple.Safari"
        r.modifierHandler?(ModifierRelease(key: .rightCommand, held: 2, alone: true))
        r.clipboardHandler?()                                   // 不是终端：不粘贴
        #expect(r.pastes == 1)
    }

    /// knot.keystroke：模拟任意按键，修饰键可以不带
    @Test func keystrokeSendsCombos() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: """
        knot.keystroke("return")
        knot.keystroke([], "tab")
        knot.keystroke("cmd+shift", "t")
        knot.keystroke(["ctrl"], "a")
        """)
        #expect(e.error == nil)
        #expect(r.strokes == [
            KeyCombo(keyCode: UInt32(kVK_Return), modifiers: 0),
            KeyCombo(keyCode: UInt32(kVK_Tab), modifiers: 0),
            KeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(cmdKey | shiftKey)),
            KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey)),
        ])
    }

    @Test func keystrokeRejectsUnknownKey() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.keystroke('cmd', 'nope')")
        #expect(e.error?.contains("nope") == true)
        #expect(r.strokes.isEmpty)
    }

    /// examples/scripts 里的例子要能原样跑
    @Test func quickWriteExampleFileRuns() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("examples/scripts/claude-quick-write-terminal.js")
        let r = Recorder()
        let e = engine(r)
        e.load(source: try String(contentsOf: url, encoding: .utf8))
        #expect(e.error == nil)
        r.modifierHandler?(ModifierRelease(key: .rightCommand, held: 1, alone: true))
        r.clipboardHandler?()
        #expect(r.pastes == 1)
    }

    /// 重新加载：停掉上一版开的监听
    @Test func reloadStopsWatchers() {
        let r = Recorder()
        let e = engine(r)
        e.load(source: "knot.onModifier('rightCmd', () => {}); knot.onClipboardChange(() => {})")
        e.load(source: "knot.log('plain')")
        #expect(r.modifierHandler == nil)
        #expect(r.clipboardHandler == nil)
        #expect(r.modifierStops >= 1)
        #expect(r.clipboardStops >= 1)
    }
}
