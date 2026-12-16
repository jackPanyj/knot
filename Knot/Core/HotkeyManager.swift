import Carbon.HIToolbox
import os
import Foundation

/// 用 Carbon 注册全局快捷键（不需要辅助功能权限）
@MainActor
final class HotkeyManager {
    nonisolated static let log = Logger(subsystem: "com.jack.knot", category: "hotkey")
    private(set) var failed: Set<HotkeyAction> = []
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var combos: [UInt32: KeyCombo] = [:]
    private var nextID: UInt32 = 1

    // Carbon 的事件回调是全局的，按 hotkey id 分发到对应的 manager
    nonisolated(unsafe) private static var registry: [UInt32: HotkeyManager] = [:]
    nonisolated(unsafe) private static var globalNextID: UInt32 = 1
    nonisolated(unsafe) private static var handlerInstalled = false
    private static let signature: OSType = 0x4A_54_4B_59 // "JTKY"

    /// 注册成功返回 true；被占用等原因失败时返回 false，并记进 failed
    @discardableResult
    func register(_ combo: KeyCombo, for action: HotkeyAction, handler: @escaping () -> Void) -> Bool {
        guard register(combo, label: action.rawValue, handler: handler) else {
            failed.insert(action)
            return false
        }
        failed.remove(action)
        return true
    }

    /// 不属于 Knot 功能的快捷键（比如 App 快捷键）：失败只返回 false，不记进 failed
    @discardableResult
    func register(_ combo: KeyCombo, label: String, handler: @escaping () -> Void) -> Bool {
        Self.installHandlerIfNeeded()
        let id = Self.globalNextID
        Self.globalNextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID,
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        if status == OSStatus(eventHotKeyExistsErr) {
            // 别的 App 也注册了同一个组合（不一定在用）：退回共享注册，看能不能收到
            Self.log.error("hotkey \(combo.display, privacy: .public) is held by another app; retrying non-exclusive")
            status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        }
        guard status == noErr, let ref else {
            Self.log.error("hotkey \(combo.display, privacy: .public) for \(label, privacy: .public) failed: \(status, privacy: .public)")
            AppLog.shared.write("hotkey \(combo.display) for \(label) failed: \(status)", level: "error")
            return false
        }
        Self.log.info("hotkey \(combo.display, privacy: .public) registered for \(label, privacy: .public)")
        refs[id] = ref
        handlers[id] = handler
        combos[id] = combo
        Self.registry[id] = self
        return true
    }

    func unregisterAll() {
        for (id, ref) in refs {
            UnregisterEventHotKey(ref)
            Self.registry[id] = nil
        }
        refs.removeAll()
        handlers.removeAll()
        combos.removeAll()
        failed.removeAll()
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    /// 菜单开着时 Carbon 快捷键收不到（按键都交给了菜单）：MenuKeyTap 截到按键后用这个按组合找到快捷键并触发
    static func fireMatching(keyCode: UInt32, modifiers: UInt32) -> Bool {
        for (id, mgr) in registry {
            guard let c = mgr.combos[id], c.keyCode == keyCode, c.modifiers == modifiers else { continue }
            mgr.fire(id)
            return true
        }
        return false
    }

    private static func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            MainActor.assumeIsolated {
                HotkeyManager.log.info("hotkey fired id=\(id, privacy: .public)")
                HotkeyManager.registry[id]?.fire(id)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
