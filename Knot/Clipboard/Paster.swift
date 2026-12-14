import AppKit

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
