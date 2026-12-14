import Testing
import AppKit
@testable import Knot

struct CaptureOwnWindowsTests {
    /// 自己的翻译窗口、钉图（浮动层）也要能单击选中；菜单栏、别人的浮动层不选
    @Test func selectableWindows() {
        let me: pid_t = 100
        #expect(ScreenCapturer.isSelectable(layer: 0, owner: 200, me: me))
        #expect(ScreenCapturer.isSelectable(layer: 0, owner: me, me: me))
        #expect(ScreenCapturer.isSelectable(layer: Int(CGWindowLevelForKey(.floatingWindow)), owner: me, me: me))
        #expect(!ScreenCapturer.isSelectable(layer: Int(CGWindowLevelForKey(.floatingWindow)), owner: 200, me: me))
        #expect(!ScreenCapturer.isSelectable(layer: Int(CGWindowLevelForKey(.statusWindow)), owner: me, me: me))
    }
}

@MainActor
struct FloatingPanelHoldOpenTests {
    /// 截图期间失焦也不关（截完还要能接着用）
    @Test func holdOpenKeepsPanelDuringCapture() {
        let p = FloatingPanel(contentRect: NSRect(x: -4000, y: -4000, width: 100, height: 100), closesOnResignKey: true)
        p.orderFrontRegardless()
        FloatingPanel.holdOpen = true
        p.resignKey()
        #expect(p.isVisible)
        FloatingPanel.holdOpen = false
        p.resignKey()
        #expect(!p.isVisible)
    }
}

@MainActor
struct DarkPanelTests {
    /// 启动器、翻译窗口按深色设计：系统是浅色模式时也要用深色外观，不然毛玻璃发灰
    @Test func borderlessPanelsAreAlwaysDark() {
        let p = FloatingPanel(contentRect: NSRect(x: -4000, y: -4000, width: 100, height: 100), closesOnResignKey: true, borderless: true)
        #expect(p.appearance?.name == .darkAqua)
    }
}
