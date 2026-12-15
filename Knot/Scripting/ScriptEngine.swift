import Foundation
import JavaScriptCore

/// 脚本能做的事（真实实现在 AppDelegate 里接上；测试里换成记录用的）
struct ScriptActions {
    /// 找不到 App 返回 false
    var openApp: (String, ScriptPlacement?) -> Bool = { _, _ in true }
    var moveWindow: (ScriptPlacement) -> Void = { _ in }
    var alert: (String) -> Void = { _ in }
    var log: (String) -> Void = { _ in }
}

/// 跑 ~/.config/knot/init.js（像 Hammerspoon 的 init.lua）：启动和文件保存时从头执行一遍，
/// knot.hotkey 注册全局快捷键，按下时回调脚本里的函数。用系统自带的 JavaScriptCore，碰不到文件和网络
@MainActor
final class ScriptEngine: ObservableObject {
    static let defaultURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/knot/init.js")

    @Published private(set) var hotkeyCount = 0
    /// 最近一次出错的说明（语法错误带行号）
    @Published private(set) var error: String?
    @Published private(set) var fileExists = false

    private let actions: ScriptActions
    private let register: (KeyCombo, String, @escaping () -> Void) -> Bool
    private let unregisterAll: () -> Void
    /// Knot 自己占着的快捷键 → 功能名（脚本不能再注册，否则两边都会触发）
    private let reserved: () -> [KeyCombo: String]
    private var context: JSContext?
    private var sourceName = "init.js"

    init(actions: ScriptActions, register: @escaping (KeyCombo, String, @escaping () -> Void) -> Bool,
         unregisterAll: @escaping () -> Void, reserved: @escaping () -> [KeyCombo: String]) {
        self.actions = actions
        self.register = register
        self.unregisterAll = unregisterAll
        self.reserved = reserved
    }

    func loadFile(at url: URL) {
        sourceName = url.lastPathComponent
        guard let source = try? String(contentsOf: url, encoding: .utf8) else {
            fileExists = FileManager.default.fileExists(atPath: url.path)
            reset()
            if fileExists { error = String(localized: "读不了脚本文件") }
            return
        }
        fileExists = true
        load(source: source, name: url.lastPathComponent)
    }

    func load(source: String, name: String = "init.js") {
        sourceName = name
        reset()
        guard let ctx = JSContext() else { return }
        ctx.name = "Knot"
        ctx.exceptionHandler = { [weak self] _, exception in
            MainActor.assumeIsolated { self?.record(exception) }
        }
        let knot = JSValue(newObjectIn: ctx)!
        let hotkey: @convention(block) (JSValue, JSValue, JSValue) -> Void = { [weak self] mods, key, fn in
            MainActor.assumeIsolated { self?.addHotkey(mods, key, fn) }
        }
        let openApp: @convention(block) (JSValue, JSValue) -> Void = { [weak self] app, opts in
            MainActor.assumeIsolated { self?.openApp(app, opts) }
        }
        let moveWindow: @convention(block) (JSValue) -> Void = { [weak self] opts in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let p = self.placement(opts, required: true, call: "knot.moveWindow") else { return }
                self.actions.moveWindow(p)
            }
        }
        let alert: @convention(block) (JSValue) -> Void = { [weak self] text in
            MainActor.assumeIsolated { self?.actions.alert(text.toString() ?? "") }
        }
        let log: @convention(block) (JSValue) -> Void = { [weak self] text in
            MainActor.assumeIsolated { self?.actions.log(text.toString() ?? "") }
        }
        knot.setObject(hotkey, forKeyedSubscript: "hotkey" as NSString)
        knot.setObject(openApp, forKeyedSubscript: "openApp" as NSString)
        knot.setObject(moveWindow, forKeyedSubscript: "moveWindow" as NSString)
        knot.setObject(alert, forKeyedSubscript: "alert" as NSString)
        knot.setObject(log, forKeyedSubscript: "log" as NSString)
        ctx.setObject(knot, forKeyedSubscript: "knot" as NSString)
        context = ctx
        ctx.evaluateScript(source, withSourceURL: URL(string: "file:///\(name)"))
    }

    private func reset() {
        unregisterAll()
        hotkeyCount = 0
        error = nil
        context = nil
    }

    // MARK: knot.* 的实现

    private func addHotkey(_ mods: JSValue, _ key: JSValue, _ fn: JSValue) {
        let modifiers: [String]
        if mods.isString {
            modifiers = (mods.toString() ?? "").split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        } else if mods.isArray {
            modifiers = (mods.toArray() ?? []).compactMap { $0 as? String }
        } else {
            modifiers = []
        }
        let keyName = key.toString() ?? ""
        guard let combo = KeyCombo.parse(modifiers: modifiers, key: keyName) else {
            fail(String(localized: "knot.hotkey：不认识的快捷键 \(modifiers.joined(separator: "+")) + \(keyName)"))
            return
        }
        guard fn.isObject else {
            fail(String(localized: "knot.hotkey：第三个参数要是函数（\(combo.display)）"))
            return
        }
        if let owner = reserved()[combo] {
            fail(String(localized: "knot.hotkey：\(combo.display) 已经是 Knot「\(owner)」的快捷键"))
            return
        }
        // 回调里抛的错由 exceptionHandler 记下
        let ok = register(combo, "script \(combo.display)") { _ = fn.call(withArguments: []) }
        if ok {
            hotkeyCount += 1
        } else {
            fail(String(localized: "knot.hotkey：\(combo.display) 被别的 App 占用了"))
        }
    }

    private func openApp(_ app: JSValue, _ opts: JSValue) {
        let name = app.isString ? app.toString() ?? "" : ""
        guard !name.isEmpty else { fail(String(localized: "knot.openApp：要写 App 的名字或 bundle ID")); return }
        let p: ScriptPlacement?
        if opts.isUndefined || opts.isNull {
            p = nil
        } else {
            guard let parsed = placement(opts, required: true, call: "knot.openApp") else { return }
            p = parsed
        }
        if !actions.openApp(name, p) { fail(String(localized: "knot.openApp：找不到 App「\(name)」")) }
    }

    /// { at: "topRight", width: 0.5, height: 0.5 }；left / right 默认占满高度，其他默认 50%
    private func placement(_ opts: JSValue, required: Bool, call: String) -> ScriptPlacement? {
        let at = opts.isObject ? opts.forProperty("at") : nil
        guard let at, at.isString, let raw = at.toString() else {
            if required { fail(String(localized: "\(call)：要写 at（\(Self.anchorList)）")) }
            return nil
        }
        guard let anchor = WindowAnchor(rawValue: raw) else {
            fail(String(localized: "\(call)：不认识的位置 \(raw)（可选 \(Self.anchorList)）"))
            return nil
        }
        func number(_ key: String, _ fallback: Double) -> Double {
            guard let v = opts.forProperty(key), v.isNumber else { return fallback }
            return v.toDouble()
        }
        let tall = anchor == .left || anchor == .right
        return ScriptPlacement(anchor: anchor, width: number("width", 0.5), height: number("height", tall ? 1 : 0.5))
    }

    private static let anchorList = WindowAnchor.allCases.map(\.rawValue).joined(separator: " / ")

    // MARK: 出错

    private func fail(_ message: String) {
        error = message
        knotLog("script: \(message)", level: "error")
    }

    private func record(_ exception: JSValue?) {
        guard let exception else { return }
        let line = exception.forProperty("line").flatMap { $0.isNumber ? Int($0.toInt32()) : nil }
        let message = exception.toString() ?? "error"
        fail(line.map { "\(sourceName):\($0): \(message)" } ?? "\(sourceName): \(message)")
    }

    // MARK: 模板

    static let template = """
    // Knot 脚本：保存后自动重新加载。用 JavaScript 写，只能用下面这几个 knot.* 接口。
    //
    // knot.hotkey(修饰键, 键, 函数)
    //   修饰键："cmd" "alt" "ctrl" "shift"，数组或 "cmd+alt" 都行；"hyper" = 四个一起按
    //   键："L"、"1"、"space"、"return"、"left"、"f5"……
    // knot.openApp(App 名字或 bundle ID, { at, width, height })   打开或切到 App，可选摆放窗口
    // knot.moveWindow({ at, width, height })                    摆放最前面的窗口
    //   at："topLeft" "topRight" "top" "center" "left" "right"
    //   width / height：占主屏可用区域的比例，0.1～1
    // knot.alert("文字")   屏幕上弹个小提示
    // knot.log("文字")     写进 Knot 的日志
    //
    // 摆放窗口需要辅助功能权限（系统设置 → 隐私与安全性 → 辅助功能，勾上 Knot）。

    // const hyper = "hyper"   // 比如用 Karabiner 把 Caps Lock 改成 ⌘⌥⌃⇧
    // knot.hotkey(hyper, "T", () => knot.openApp("Terminal", { at: "topRight", width: 0.5, height: 0.6 }))
    // knot.hotkey(["ctrl", "alt"], "left", () => knot.moveWindow({ at: "left" }))
    // knot.hotkey(["ctrl", "alt"], "right", () => knot.moveWindow({ at: "right" }))
    // knot.hotkey(["ctrl", "alt"], "return", () => knot.moveWindow({ at: "center", width: 1, height: 1 }))

    """
}
