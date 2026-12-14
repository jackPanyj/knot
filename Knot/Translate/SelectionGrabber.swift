import AppKit
import ApplicationServices

/// 取当前 App 里选中的文字
enum SelectionGrabber {
    @MainActor
    static func grab() async -> String? {
        guard Permissions.accessibility else {
            Permissions.request(.accessibility)
            return nil
        }
        if let text = viaAccessibility(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        return await viaCopy()
    }

    /// 辅助功能接口直接读选中文字：原生 App 大多支持，不碰剪贴板
    @MainActor
    private static func viaAccessibility() -> String? {
        let system = AXUIElementCreateSystemWide()
        var focused: AnyObject?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID() else { return nil }
        var selected: AnyObject?
        guard AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected) == .success else { return nil }
        return selected as? String
    }

    /// 读不到时模拟一次 ⌘C，读完把剪贴板恢复原样；期间剪贴板历史不记录
    @MainActor
    private static func viaCopy() async -> String? {
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = pb.pasteboardItems?.map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        } ?? []
        ClipboardMonitor.suspendCount += 1
        defer {
            // 晚一点再恢复记录，让监听器先把这几次变化跳过
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                ClipboardMonitor.suspendCount -= 1
            }
        }
        let before = pb.changeCount
        postCommandC()
        var text: String?
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(15))
            if pb.changeCount != before {
                text = pb.string(forType: .string)
                break
            }
        }
        guard pb.changeCount != before else { return nil } // 什么都没选，剪贴板没变，不用恢复
        restore(saved, to: pb)
        return text
    }

    @MainActor
    private static func restore(_ saved: [[(NSPasteboard.PasteboardType, Data)]], to pb: NSPasteboard) {
        pb.clearContents()
        let marker = NSPasteboard.PasteboardType(ClipboardFilter.ownMarkerType)
        var items: [NSPasteboardItem] = saved.map { pairs in
            let item = NSPasteboardItem()
            for (type, data) in pairs { item.setData(data, forType: type) }
            return item
        }
        if items.isEmpty { items = [NSPasteboardItem()] }
        items[0].setData(Data(), forType: marker)
        pb.writeObjects(items)
    }

    private static func postCommandC() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
