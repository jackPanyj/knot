import AppKit
import Carbon.HIToolbox

/// 把历史里的一条写回剪贴板，或者直接粘贴到当前 App
@MainActor
enum Paster {
    static let marker = NSPasteboard.PasteboardType(ClipboardFilter.ownMarkerType)

    static func write(_ item: ClipboardItem, store: ClipboardStore) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.kind {
        case .text:
            pb.setString(item.text, forType: .string)
        case .richText:
            if let path = item.payloadPath, let rtf = FileManager.default.contents(atPath: path) {
                pb.setData(rtf, forType: .rtf)
            }
            pb.setString(item.text, forType: .string)
        case .image:
            if let path = item.payloadPath, let png = FileManager.default.contents(atPath: path) {
                pb.setData(png, forType: .png)
                if let tiff = NSImage(data: png)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
            }
        case .files:
            pb.writeObjects(item.fileURLs as [NSURL])
        }
        pb.setData(Data(), forType: marker)
        try? store.touch(item.id)
    }

    /// 写进剪贴板再模拟 ⌘V。没有辅助功能权限时只写剪贴板
    static func paste(_ item: ClipboardItem, store: ClipboardStore) {
        write(item, store: store)
        guard Permissions.accessibility else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { sendCommandV() }
    }

    /// 模拟按一次组合键（knot.keystroke）。修饰键用 Carbon 的位（KeyCombo.modifiers）
    static func send(_ combo: KeyCombo) {
        var flags: CGEventFlags = []
        if combo.modifiers & UInt32(cmdKey) != 0 { flags.insert(.maskCommand) }
        if combo.modifiers & UInt32(optionKey) != 0 { flags.insert(.maskAlternate) }
        if combo.modifiers & UInt32(controlKey) != 0 { flags.insert(.maskControl) }
        if combo.modifiers & UInt32(shiftKey) != 0 { flags.insert(.maskShift) }
        let src = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(combo.keyCode)
        let down = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: true)
        down?.flags = flags
        let up = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: false)
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    static func sendCommandV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
