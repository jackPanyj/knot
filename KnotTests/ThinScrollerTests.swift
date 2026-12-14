import Testing
import AppKit
@testable import Knot

@MainActor
struct ThinScrollerTests {
    /// 系统设成「始终显示滚动条」（或接了鼠标）时，列表默认是粗的传统滚动条；我们的面板一律用细的浮层滚动条
    @Test func forcesOverlayStyleAndKeepsItAfterSystemChange() {
        let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        sv.scrollerStyle = .legacy
        ThinScrollers.apply(to: sv)
        #expect(sv.scrollerStyle == .overlay)
        #expect(!sv.hasVerticalScroller && !sv.hasHorizontalScroller)
        sv.scrollerStyle = .legacy   // 系统切换偏好时 AppKit 会改回去
        NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        #expect(sv.scrollerStyle == .overlay)
    }

    @Test func findsEnclosingScrollView() {
        let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let doc = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 300))
        sv.documentView = doc
        let probe = NSView()
        doc.addSubview(probe)
        #expect(ThinScrollers.scrollView(near: probe) === sv)
    }
}

@MainActor
struct PanelSettingsShortcutTests {
    /// 在启动器、翻译、剪贴板这些浮窗里按 ⌘, 打开设置（浮窗不激活 App，主菜单的 ⌘, 收不到）
    @Test func commandCommaOpensSettings() throws {
        var opened = 0
        FloatingPanel.openSettings = { opened += 1 }
        defer { FloatingPanel.openSettings = nil }
        let p = FloatingPanel(contentRect: NSRect(x: -4000, y: -4000, width: 100, height: 100), closesOnResignKey: true, borderless: true)
        let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                              windowNumber: p.windowNumber, context: nil, characters: ",",
                                              charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43))
        #expect(p.performKeyEquivalent(with: e))
        #expect(opened == 1)
    }

    /// 中文输入法可能把逗号给成全角「，」，或者开着大写锁定：按键位认，照样打开设置；⌘⇧, 这类组合不算
    @Test func commandCommaWithIMEOrCapsLock() throws {
        var opened = 0
        FloatingPanel.openSettings = { opened += 1 }
        defer { FloatingPanel.openSettings = nil }
        func press(_ chars: String, _ flags: NSEvent.ModifierFlags) throws -> Bool {
            let p = FloatingPanel(contentRect: NSRect(x: -4000, y: -4000, width: 100, height: 100), closesOnResignKey: true, borderless: true)
            let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                                  windowNumber: p.windowNumber, context: nil, characters: chars,
                                                  charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 43))
            return p.performKeyEquivalent(with: e)
        }
        #expect(try press("，", .command))
        #expect(try press(",", [.command, .capsLock]))
        #expect(opened == 2)
        #expect(try !press("<", [.command, .shift]))
        #expect(opened == 2)
    }
}
