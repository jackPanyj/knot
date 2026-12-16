import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Knot 的菜单开着时，按键都交给菜单，Carbon 注册的快捷键要等菜单关了才收到（截图就截不到菜单）。
/// 菜单打开期间临时开一个按键监听：按下的组合是 Knot 的快捷键就直接触发、吞掉这次按键；菜单一关就停。
@MainActor
final class MenuKeyTap {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    nonisolated static func carbonModifiers(_ f: CGEventFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.maskControl) { m |= UInt32(controlKey) }
        if f.contains(.maskAlternate) { m |= UInt32(optionKey) }
        if f.contains(.maskShift) { m |= UInt32(shiftKey) }
        if f.contains(.maskCommand) { m |= UInt32(cmdKey) }
        return m
    }

    func start() {
        guard tap == nil else { return }
        let callback: CGEventTapCallBack = { _, type, event, _ in
            guard type == .keyDown else { return Unmanaged.passUnretained(event) }
            let key = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
            let mods = MenuKeyTap.carbonModifiers(event.flags)
            guard mods != 0 else { return Unmanaged.passUnretained(event) }   // 不带修饰键的留给菜单（上下键、回车）
            let hit = MainActor.assumeIsolated { HotkeyManager.fireMatching(keyCode: key, modifiers: mods) }
            return hit ? nil : Unmanaged.passUnretained(event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
                                        callback: callback, userInfo: nil) else {
            knotLog("menu key tap unavailable (needs accessibility)", level: "warn")
            return
        }
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)   // 菜单开着时主线程在 eventTracking 模式，commonModes 才收得到
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t
        source = src
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }
}
