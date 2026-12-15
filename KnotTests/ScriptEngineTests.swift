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
    }

    private func engine(_ r: Recorder, reserved: [KeyCombo: String] = [:]) -> ScriptEngine {
        var actions = ScriptActions()
        actions.openApp = { r.opened.append(($0, $1)); return true }
        actions.moveWindow = { r.moved.append($0) }
        actions.alert = { r.alerts.append($0) }
        actions.log = { r.logs.append($0) }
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
}
