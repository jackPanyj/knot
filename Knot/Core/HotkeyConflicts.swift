import Carbon.HIToolbox

/// Carbon 全局快捷键允许多个 App 注册同一组合，注册本身不会失败，
/// 所以对已知会抢同一快捷键的 App 单独检查：它们在运行时提示冲突。
enum HotkeyConflicts {
    private struct Known { let bundleID: String; let name: String; let combo: KeyCombo }

    private static let known: [Known] = [
        Known(bundleID: "com.zzd.Xnip", name: "Xnip", combo: KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey))),
        Known(bundleID: "com.hezongyidev.Bob", name: "Bob", combo: KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey))),
        Known(bundleID: "com.hezongyidev.Bob", name: "Bob", combo: KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(optionKey))),
        Known(bundleID: "com.hezongyidev.Bob", name: "Bob", combo: KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey))),
        Known(bundleID: "com.raycast.macos", name: "Raycast", combo: KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey))),
        // Raycast、Alfred 默认都是 ⌥Space
        Known(bundleID: "com.raycast.macos", name: "Raycast", combo: KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))),
        Known(bundleID: "com.runningwithcrayons.Alfred", name: "Alfred", combo: KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))),
    ]

    /// 返回 冲突的功能 → 占用它的 App 名。system：系统自己占着的组合（比如 Spotlight 的 ⌘Space），
    /// 系统快捷键优先，Knot 注册「成功」也收不到按键，所以要单独查
    static func conflicts(hotkeys: [HotkeyAction: KeyCombo], runningBundleIDs: Set<String>,
                          system: [KeyCombo: String] = [:]) -> [HotkeyAction: String] {
        var out: [HotkeyAction: String] = [:]
        for (action, combo) in hotkeys {
            if let name = system[combo] {
                out[action] = name
            } else if let k = known.first(where: { $0.combo == combo && runningBundleIDs.contains($0.bundleID) }) {
                out[action] = k.name
            }
        }
        return out
    }
}

/// 读系统「键盘快捷键」里的设置（~/Library/Preferences/com.apple.symbolichotkeys.plist）
enum SystemShortcuts {
    /// Spotlight 的快捷键（编号 64）；关掉了返回 nil
    static func spotlight(_ plist: [String: Any]) -> KeyCombo? {
        guard let all = plist["AppleSymbolicHotKeys"] as? [String: Any],
              let item = all["64"] as? [String: Any],
              (item["enabled"] as? Bool) ?? (item["enabled"] as? Int == 1),
              let value = item["value"] as? [String: Any],
              let p = value["parameters"] as? [Int], p.count == 3 else { return nil }
        let cocoa = p[2]
        var mods = 0
        if cocoa & 1_048_576 != 0 { mods |= cmdKey }
        if cocoa & 524_288 != 0 { mods |= optionKey }
        if cocoa & 262_144 != 0 { mods |= controlKey }
        if cocoa & 131_072 != 0 { mods |= shiftKey }
        return KeyCombo(keyCode: UInt32(p[1]), modifiers: UInt32(mods))
    }

    /// 当前系统占着的组合 → 名字
    static func current() -> [KeyCombo: String] {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let combo = spotlight(plist) else { return [:] }
        return [combo: "Spotlight"]
    }

    /// 系统设置 → 键盘 → 键盘快捷键
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts")!
}
