import AppKit
import Carbon.HIToolbox

/// knot.onModifier 能监听的修饰键。只认分左右的写法：「cmd」这种不分左右的会让两边都触发
enum ModifierKey: String, CaseIterable, Sendable {
    case leftCommand, rightCommand, leftOption, rightOption, leftControl, rightControl, leftShift, rightShift, fn

    /// 脚本里的写法（不分大小写），cmd / command、option / alt、ctrl / control 都行
    init?(name: String) {
        let n = name.lowercased()
        let table: [String: ModifierKey] = [
            "leftcmd": .leftCommand, "leftcommand": .leftCommand,
            "rightcmd": .rightCommand, "rightcommand": .rightCommand,
            "leftoption": .leftOption, "leftalt": .leftOption,
            "rightoption": .rightOption, "rightalt": .rightOption,
            "leftctrl": .leftControl, "leftcontrol": .leftControl,
            "rightctrl": .rightControl, "rightcontrol": .rightControl,
            "leftshift": .leftShift, "rightshift": .rightShift,
            "fn": .fn, "globe": .fn,
        ]
        guard let key = table[n] else { return nil }
        self = key
    }

    init?(keyCode: Int64) {
        // 新款键盘的 🌐 键有时报 179
        if keyCode == 179 { self = .fn; return }
        guard let key = Self.allCases.first(where: { Int64($0.keyCode) == keyCode }) else { return nil }
        self = key
    }

    var keyCode: Int {
        switch self {
        case .leftCommand: kVK_Command
        case .rightCommand: kVK_RightCommand
        case .leftOption: kVK_Option
        case .rightOption: kVK_RightOption
        case .leftControl: kVK_Control
        case .rightControl: kVK_RightControl
        case .leftShift: kVK_Shift
        case .rightShift: kVK_RightShift
        case .fn: kVK_Function
        }
    }

    /// 事件 flags 里区分左右的那一位（IOKit 的 NX_DEVICE*KEYMASK）
    var deviceMask: UInt64 {
        switch self {
        case .leftControl: 0x0000_0001
        case .leftShift: 0x0000_0002
        case .rightShift: 0x0000_0004
        case .leftCommand: 0x0000_0008
        case .rightCommand: 0x0000_0010
        case .leftOption: 0x0000_0020
        case .rightOption: 0x0000_0040
        case .rightControl: 0x0000_2000
        case .fn: 0x0080_0000   // fn 不分左右，用 maskSecondaryFn
        }
    }

    static let nameList = "rightCmd / rightOption / rightCtrl / rightShift / leftCmd / leftOption / leftCtrl / leftShift / fn"
}

/// 一次「按住修饰键、松开」
struct ModifierRelease: Equatable, Sendable {
    var key: ModifierKey
    /// 按了多久（秒）
    var held: TimeInterval
    /// 按住期间没按别的键、没点鼠标、也没同时按别的修饰键
    var alone: Bool
}

/// 从键盘鼠标事件里认出修饰键的按下和松开（纯逻辑，方便测试）
struct ModifierTapState {
    private var downAt: [ModifierKey: TimeInterval] = [:]
    /// 按住期间夹了别的输入的键
    private var mixed: Set<ModifierKey> = []

    mutating func handle(_ type: CGEventType, keyCode: Int64, flags: UInt64, at time: TimeInterval) -> ModifierRelease? {
        switch type {
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown:
            mixed.formUnion(downAt.keys)
            return nil
        case .flagsChanged:
            // Caps Lock 这类不认识的修饰键也算夹了别的输入
            guard let key = ModifierKey(keyCode: keyCode) else {
                mixed.formUnion(downAt.keys)
                return nil
            }
            if flags & key.deviceMask != 0 {
                guard downAt[key] == nil else { return nil }
                if !downAt.isEmpty {
                    mixed.formUnion(downAt.keys)
                    mixed.insert(key)
                }
                downAt[key] = time
                return nil
            }
            // 松开；没见过按下的（Knot 启动前就按着）不报
            guard let start = downAt.removeValue(forKey: key) else { return nil }
            let alone = !mixed.contains(key)
            mixed.remove(key)
            return ModifierRelease(key: key, held: time - start, alone: alone)
        default:
            return nil
        }
    }
}

/// 事件回调里要用的状态（回调在 EventTapThread 上跑，通知回主线程）
private final class ModifierTapBox: @unchecked Sendable {
    var state = ModifierTapState()
    var tap: CFMachPort?
    var onRelease: (@MainActor (ModifierRelease) -> Void)?
}

/// 监听修饰键的单独按下：只看不改，事件原样放行。和 Caps Lock 当 Hyper 键一样用辅助功能权限
/// （只读的监听要另外的「输入监控」权限，所以这里也开成可修改的监听，但从不改事件）
@MainActor
final class ModifierWatcher {
    private let box = ModifierTapBox()
    private var source: CFRunLoopSource?
    /// 主线程这边记着的监听（box.tap 在监听线程上异步清，停了马上再开时不能看它）
    private var tap: CFMachPort?

    /// 没有辅助功能权限、开不起来时返回 false
    func start(_ onRelease: @escaping @MainActor (ModifierRelease) -> Void) -> Bool {
        box.onRelease = onRelease
        if tap != nil { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let box = Unmanaged<ModifierTapBox>.fromOpaque(refcon).takeUnretainedValue()
            // 系统觉得回调太慢会把监听停掉，重新打开
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = box.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            let release = box.state.handle(type, keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                                           flags: event.flags.rawValue, at: ProcessInfo.processInfo.systemUptime)
            if let release {
                DispatchQueue.main.async { MainActor.assumeIsolated { box.onRelease?(release) } }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: callback, userInfo: refcon) else {
            box.onRelease = nil
            return false
        }
        box.tap = tap
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)!
        // 和 Hyper 键一样挂在单独的线程上：它拦着所有按键，主线程一卡就拖慢整台机器的打字
        EventTapThread.shared.add(src)
        CGEvent.tapEnable(tap: tap, enable: true)
        source = src
        knotLog("script: modifier watch on")
        return true
    }

    func stop() {
        box.onRelease = nil
        guard let tap else { return }
        self.tap = nil
        let old: CFMachPort? = tap
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        if let source { EventTapThread.shared.remove(source) }
        source = nil
        let box = box
        // 停了马上再开时，新的监听已经放进 box：只清自己这一个
        let oldID = old.map(ObjectIdentifier.init)
        EventTapThread.shared.perform {
            guard box.tap.map(ObjectIdentifier.init) == oldID else { return }
            box.tap = nil
            box.state = ModifierTapState()
        }
        knotLog("script: modifier watch off")
    }
}

/// knot.onClipboardChange：每 0.2 秒看一次剪贴板的变化计数。不读剪贴板内容，
/// 也不受剪贴板历史开关的影响（历史关了、暂停了照样通知）
@MainActor
final class PasteboardChangeWatcher {
    private var timer: Timer?
    private var last = 0
    private var onChange: (@MainActor () -> Void)?

    func start(_ onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        guard timer == nil else { return }
        last = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = NSPasteboard.general.changeCount
                guard now != self.last else { return }
                self.last = now
                self.onChange?()
            }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        onChange = nil
    }
}

