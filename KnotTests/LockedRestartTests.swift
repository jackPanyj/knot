import AppKit
import Foundation
import Testing
@testable import Knot

/// 锁屏后内存偏高就悄悄重启：什么时候该重启、什么时候不能打断
@MainActor
struct LockedRestartTests {
    private final class Fake {
        var memory = 210
        var uptime: TimeInterval = 7200
        var locked = true
        var busy: String?
        var restarts = 0
        var env: LockedRestart.Environment {
            .init(memoryMB: { self.memory }, uptime: { self.uptime }, isLocked: { self.locked }, busy: { self.busy }, restart: { self.restarts += 1 })
        }
    }

    private func make(_ f: Fake) -> LockedRestart { LockedRestart(environment: f.env, delay: .milliseconds(20), retry: .milliseconds(20)) }
    private func wait(_ ms: Int = 200) async { try? await Task.sleep(for: .milliseconds(ms)) }

    @Test func decides() {
        func d(_ mb: Int, up: TimeInterval = 7200, locked: Bool = true, busy: String? = nil) -> LockedRestart.Decision {
            LockedRestart.decide(memoryMB: mb, uptime: up, isLocked: locked, busy: busy)
        }
        #expect(d(151) == .restart)
        #expect(d(150) == .wait(nil))
        // 刚启动不久就不再重启，免得一直重启下去
        #expect(d(400, up: 3599) == .wait(nil))
        #expect(d(400, locked: false) == .wait(nil))
        #expect(d(400, busy: "recording") == .wait("recording"))
        // 内存不高时，忙不忙都不用管
        #expect(d(80, busy: "recording") == .wait(nil))
    }

    @Test func restartsOnceAfterLock() async {
        let f = Fake(), r = make(f)
        r.screenLocked()
        #expect(f.restarts == 0)   // 不是一锁就重启，留一点时间给马上回来的人
        await wait()
        #expect(f.restarts == 1)
    }

    /// 刚锁上就解锁：不重启
    @Test func unlockCancels() async {
        let f = Fake(), r = make(f)
        r.screenLocked()
        r.screenUnlocked()
        await wait()
        #expect(f.restarts == 0)
    }

    /// 锁屏时正在录屏：录完了、还锁着，再重启
    @Test func retriesWhenFree() async {
        let f = Fake(), r = make(f)
        f.busy = "recording"
        r.screenLocked()
        await wait()
        #expect(f.restarts == 0)
        f.busy = nil
        await wait()
        #expect(f.restarts == 1)
    }

    // MARK: 开着的窗口不能打断

    private func window(_ w: NSWindow) -> NSWindow { w.isReleasedWhenClosed = false; return w }

    @Test func openWindowsBlock() {
        let titled = window(NSWindow(contentRect: .init(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: true))
        let panel = window(NSPanel(contentRect: .init(x: 0, y: 0, width: 50, height: 50), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true))
        let floating = window(FloatingPanel(contentRect: .init(x: 0, y: 0, width: 50, height: 50), closesOnResignKey: true))
        for w in [titled, panel, floating] { #expect(LockedRestart.blocks(w, visible: true), "\(w.className)") }
        // 关掉（藏起来）的窗口不算
        for w in [titled, panel, floating] { #expect(!LockedRestart.blocks(w, visible: false), "\(w.className)") }
    }

    /// 菜单栏图标的窗口、钉在桌面的小组件一直都在，重启后会自己回来，不能算
    @Test func permanentWindowsDoNotBlock() {
        final class StatusBarLike: NSWindow { override var className: String { "NSStatusBarWindow" } }
        let status = window(StatusBarLike(contentRect: .init(x: 0, y: 0, width: 20, height: 20), styleMask: [.borderless], backing: .buffered, defer: true))
        #expect(!LockedRestart.blocks(status, visible: true))
        #expect(LockedRestart.permanentClasses.contains(NSStringFromClass(PinnedWidgetWindow.self)))
    }
}

struct AppRelaunchTests {
    @Test func waitsForOldProcessThenOpens() {
        let a = AppRelaunch.arguments(app: "/A B/Knot.app", pid: 42, background: false, keepAwake: false)
        #expect(a[0] == "-c")
        #expect(a[2] == "/A B/Knot.app" && a[3] == "42")
        #expect(a[1].contains("kill -0 $1"))
        #expect(a[1].contains("/usr/bin/open \"$0\""))
        #expect(!a[1].contains("caffeinate"))
    }

    /// 锁屏时重启：在后台打开；保持唤醒开着的话，中间这几秒由 caffeinate 顶上
    @Test func quietRestart() {
        let a = AppRelaunch.arguments(app: "/Knot.app", pid: 42, background: true, keepAwake: true)
        #expect(a[1].contains("/usr/bin/open -g \"$0\""))
        #expect(a[1].hasPrefix("/usr/bin/caffeinate -d -t 30 &"))
    }
}
