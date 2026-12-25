import Carbon.HIToolbox

/// 一个全局快捷键：Carbon 键码 + Carbon 修饰键
struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32

    /// 显示用的文字，例如 "⌃⌘A"
    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    static func keyName(_ code: UInt32) -> String {
        if let name = specialNames[Int(code)] { return name }
        if let letter = letters[Int(code)] { return letter }
        return "#\(code)"
    }

    private static let specialNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19",
    ]

    private static let letters: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8",
        kVK_ANSI_9: "9", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
        kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\",
        kVK_ANSI_Grave: "`",
    ]
}

extension KeyCombo {
    /// 脚本里的写法：修饰键 ["cmd", "alt", "ctrl", "shift"]（或 "hyper" = 四个都按）+ 键名（"L"、"space"、"left"、"f5"…）。
    /// 和录快捷键的规矩一样：至少带 ⌘ ⌥ ⌃ 之一，F 键可以单独用
    static func parse(modifiers: [String], key: String) -> KeyCombo? {
        guard let combo = parseStroke(modifiers: modifiers, key: key) else { return nil }
        let code = Int(combo.keyCode), mods = Int(combo.modifiers)
        let isFunctionKey = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                             kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19].contains(code)
        guard mods & (cmdKey | optionKey | controlKey) != 0 || isFunctionKey else { return nil }
        return combo
    }

    /// 模拟按键用（knot.keystroke）：和 parse 一样认名字，但修饰键可以不带，比如单按回车
    static func parseStroke(modifiers: [String], key: String) -> KeyCombo? {
        var mods = 0
        for m in modifiers {
            switch m.lowercased() {
            case "cmd", "command", "⌘": mods |= cmdKey
            case "alt", "option", "opt", "⌥": mods |= optionKey
            case "ctrl", "control", "⌃": mods |= controlKey
            case "shift", "⇧": mods |= shiftKey
            case "hyper": mods |= cmdKey | optionKey | controlKey | shiftKey
            default: return nil
            }
        }
        guard let code = keyCode(named: key) else { return nil }
        return KeyCombo(keyCode: code, modifiers: UInt32(mods))
    }

    private static let aliases: [String: Int] = [
        "space": kVK_Space, "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "escape": kVK_Escape, "esc": kVK_Escape,
        "delete": kVK_Delete, "backspace": kVK_Delete, "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
    ]

    static func keyCode(named name: String) -> UInt32? {
        let lower = name.lowercased()
        if let code = aliases[lower] { return UInt32(code) }
        // 和显示用的名字反查：A～Z、0～9、标点、F1～F19
        for (code, n) in letters where n.lowercased() == lower { return UInt32(code) }
        for (code, n) in specialNames where n.lowercased() == lower { return UInt32(code) }
        return nil
    }
}

/// 需要全局快捷键的功能
enum HotkeyAction: String, CaseIterable, Codable, Sendable {
    case capture, record, pickColor, selectionTranslate, captureTranslate, inputTranslate, clipboard, launcher, pinClipboard, togglePins, toggleMenuBarItems

    var title: String {
        switch self {
        case .capture: String(localized: "截图")
        case .record: String(localized: "录屏")
        case .pickColor: String(localized: "取色")
        case .selectionTranslate: String(localized: "划词翻译")
        case .captureTranslate: String(localized: "截图翻译")
        case .inputTranslate: String(localized: "输入翻译")
        case .clipboard: String(localized: "剪贴板历史")
        case .launcher: String(localized: "启动器")
        case .pinClipboard: String(localized: "剪贴板贴到屏幕")
        case .togglePins: String(localized: "隐藏 / 显示全部钉图")
        case .toggleMenuBarItems: String(localized: "显示 / 收起菜单栏图标")
        }
    }
}
