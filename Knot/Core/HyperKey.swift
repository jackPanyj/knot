import AppKit
import Carbon.HIToolbox

/// Caps Lock 当 Hyper 键（⌘⌥⌃⇧）：
/// 1. 用系统自带的 hidutil 把 Caps Lock 改成 F18（不装驱动；重启后失效，所以 Knot 每次启动重新设）
/// 2. 用事件监听（需要辅助功能权限）在按住 F18 时给其他键加上 ⌘⌥⌃⇧，F18 本身吞掉
enum HyperKey {
    struct Mapping: Equatable, Sendable {
        var src: UInt64
        var dst: UInt64
    }

    /// HID 用法码：键盘页 0x07 的 Caps Lock 和 F18
    static let own = Mapping(src: 0x700000039, dst: 0x70000006D)
    static let hyperFlags: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]

    /// 解析 `hidutil property --get UserKeyMapping` 的输出（OpenStep 格式的 plist，没有映射时是 "(null)"）
    static func parseMapping(_ output: String) -> [Mapping] {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != "(null)", let data = text.data(using: .utf8),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else { return [] }
        func number(_ v: Any?) -> UInt64? {
            if let n = v as? NSNumber { return n.uint64Value }
            if let s = v as? String { return UInt64(s) }
            return nil
        }
        return list.compactMap { item in
            guard let src = number(item["HIDKeyboardModifierMappingSrc"]), let dst = number(item["HIDKeyboardModifierMappingDst"]) else { return nil }
            return Mapping(src: src, dst: dst)
        }
    }

    /// 只加 / 删 Knot 这一条，别人设的映射原样保留
    static func merged(_ existing: [Mapping], enabled: Bool) -> [Mapping] {
        let others = existing.filter { $0 != own }
        return enabled ? others + [own] : others
    }

    static func json(_ mappings: [Mapping]) -> String {
        let items = mappings.map { #"{"HIDKeyboardModifierMappingSrc":\#($0.src),"HIDKeyboardModifierMappingDst":\#($0.dst)}"# }
        return #"{"UserKeyMapping":[\#(items.joined(separator: ","))]}"#
    }

    enum Decision: Equatable { case pass, swallow, addHyper }

    /// 按住 F18 期间，其他键加上 Hyper
    struct State {
        private(set) var held = false

        /// f18Down：系统报告的 F18 真实状态。监听被系统停过时会漏掉 F18 的按下，靠它补上
        mutating func handle(_ type: CGEventType, keyCode: Int64, f18Down: Bool = false) -> Decision {
            guard type == .keyDown || type == .keyUp else { return .pass }
            if keyCode == Int64(kVK_F18) {
                held = type == .keyDown
                return .swallow
            }
            if !held && f18Down { held = true }
            return held ? .addHyper : .pass
        }

        /// 监听被系统停过：可能漏掉了 F18 的松开，清掉，下一个键再按真实状态判断
        mutating func reset() { held = false }
    }

    // MARK: hidutil

    @discardableResult
    private static func hidutil(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    static func currentMapping() -> [Mapping] {
        parseMapping(hidutil(["property", "--get", "UserKeyMapping"]) ?? "")
    }

    static func applyMapping(_ enabled: Bool) {
        let current = currentMapping()
        let next = merged(current, enabled: enabled)
        guard next != current else { return }
        if hidutil(["property", "--set", json(next)]) == nil {
            knotLog("hyper key: hidutil --set failed", level: "error")
        }
    }
}

/// 事件回调里要用的状态（回调在 EventTapThread 上跑）
private final class HyperTapBox: @unchecked Sendable {
    var state = HyperKey.State()
    var tap: CFMachPort?
}

@MainActor
final class HyperKeyController {
    private let box = HyperTapBox()
    private var source: CFRunLoopSource?
    private(set) var isActive = false

    /// 打开失败（没有辅助功能权限）返回 false，此时不改 Caps Lock
    @discardableResult
    func setEnabled(_ on: Bool) -> Bool {
        if on == isActive { return true }
        if on {
            guard startTap() else {
                knotLog("hyper key: event tap unavailable (accessibility not granted)", level: "error")
                return false
            }
            HyperKey.applyMapping(true)
            isActive = true
            knotLog("hyper key on")
        } else {
            HyperKey.applyMapping(false)
            stopTap()
            isActive = false
            knotLog("hyper key off")
        }
        return true
    }

    private func startTap() -> Bool {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let box = Unmanaged<HyperTapBox>.fromOpaque(refcon).takeUnretainedValue()
            // 系统觉得回调太慢会把监听停掉，重新打开；停着的时候可能漏了 F18 的按下或松开
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = box.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                box.state.reset()
                let reason = type == .tapDisabledByTimeout ? "timeout" : "user input"
                DispatchQueue.main.async { knotLog("hyper key: event tap was disabled (\(reason)), re-enabled", level: "warn") }
                return Unmanaged.passUnretained(event)
            }
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let f18Down = !box.state.held && keyCode != Int64(kVK_F18)
                && CGEventSource.keyState(.hidSystemState, key: CGKeyCode(kVK_F18))
            switch box.state.handle(type, keyCode: keyCode, f18Down: f18Down) {
            case .pass: return Unmanaged.passUnretained(event)
            case .swallow: return nil
            case .addHyper:
                event.flags.formUnion(HyperKey.hyperFlags)
                return Unmanaged.passUnretained(event)
            }
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: CGEventMask(mask), callback: callback, userInfo: refcon) else { return false }
        box.tap = tap
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)!
        // 挂在单独的线程上：主线程卡住时监听照常工作
        EventTapThread.shared.add(src)
        CGEvent.tapEnable(tap: tap, enable: true)
        source = src
        startWakeWatch()
        return true
    }

    private func stopTap() {
        let old = box.tap
        if let tap = old {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { EventTapThread.shared.remove(source) }
        source = nil
        let box = box
        // 停了马上再开时，新的监听已经放进 box：只清自己这一个
        let oldID = old.map(ObjectIdentifier.init)
        EventTapThread.shared.perform {
            guard box.tap.map(ObjectIdentifier.init) == oldID else { return }
            box.tap = nil
            box.state = HyperKey.State()
        }
        stopWakeWatch()
    }

    // MARK: 睡眠唤醒、接上键盘后改键可能被系统清掉，补上

    private var wakeObserver: NSObjectProtocol?

    private func startWakeWatch() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HyperKeyController.reapplyMapping() }
        }
    }

    private func stopWakeWatch() {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    /// 改键还在就什么都不做；丢了补上并记一笔
    static func reapplyMapping() {
        let current = HyperKey.currentMapping()
        guard !current.contains(HyperKey.own) else { return }
        knotLog("hyper key: caps lock mapping was lost, re-applying", level: "warn")
        HyperKey.applyMapping(true)
    }

    /// Karabiner 也在改键时提醒（两个一起改 Caps Lock 会打架）
    static var karabinerRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier?.hasPrefix("org.pqrs.") == true }
    }
}
