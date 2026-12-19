import Testing
import AppKit
@testable import Knot

@MainActor
struct SettingsWindowTests {
    /// 设置窗口要开在当前桌面（窗口上次留在别的桌面时，「打开」就像没反应）
    @Test func opensOnActiveSpaceAndVisible() throws {
        let c = SettingsWindowController(settings: AppSettings(defaults: UserDefaults(suiteName: "sw-\(UUID())")!), status: SettingsStatus(), clearClipboard: {})
        c.twoFactorStore = TwoFactorStore(defaults: UserDefaults(suiteName: "sw2-\(UUID())")!, secrets: Vault().box)
        c.show()
        let w = try #require(c.windowForTesting)
        #expect(w.collectionBehavior.contains(.moveToActiveSpace))
        #expect(w.isVisible)
        w.orderOut(nil)
        c.show()   // 第二次打开（窗口已经存在）照样显示出来
        #expect(w.isVisible)
        w.close()
    }

    /// 打开设置时临时变成普通 App（有 Dock 图标），系统才肯把窗口放到别的 App 前面；关掉设置再变回菜单栏 App
    @Test func regularPolicyWhileOpen() throws {
        let c = SettingsWindowController(settings: AppSettings(defaults: UserDefaults(suiteName: "sw-\(UUID())")!), status: SettingsStatus(), clearClipboard: {})
        c.twoFactorStore = TwoFactorStore(defaults: UserDefaults(suiteName: "sw2-\(UUID())")!, secrets: Vault().box)
        c.show()
        let w = try #require(c.windowForTesting)
        #expect(NSApp.activationPolicy() == .regular)
        w.close()
        #expect(NSApp.activationPolicy() == .accessory)
    }

    /// 浮窗里按 ⌘,：先打开设置、再关浮窗（反过来的话，焦点先还给别的 App，设置窗口可能开在它后面）
    @Test func commandCommaOpensBeforeClosingPanel() throws {
        var order: [String] = []
        let p = FloatingPanel(contentRect: NSRect(x: -4000, y: -4000, width: 100, height: 100), closesOnResignKey: true, borderless: true)
        p.orderBack(nil)
        FloatingPanel.openSettings = { order.append(p.isVisible ? "open-while-visible" : "open-after-close") }
        defer { FloatingPanel.openSettings = nil }
        let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                              windowNumber: p.windowNumber, context: nil, characters: ",",
                                              charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43))
        #expect(p.performKeyEquivalent(with: e))
        #expect(order == ["open-while-visible"])
        #expect(!p.isVisible)
    }
}
