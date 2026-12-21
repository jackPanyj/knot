import Foundation

/// 键盘事件监听专用的线程。监听挂在主线程上时，主线程一卡（比如等别的 App 回应辅助功能接口），
/// 系统等不到回调就会把监听停掉，这期间按的 Hyper 组合会原样发给当前 App（没反应还「咚」一声）。
final class EventTapThread: @unchecked Sendable {
    static let shared = EventTapThread()

    private let ready = DispatchSemaphore(value: 0)
    private var runLoop: CFRunLoop?

    private init() {
        let thread = Thread { [unowned self] in
            self.runLoop = CFRunLoopGetCurrent()
            // 没有任何事件源时 run loop 会立刻返回，挂一个永远不触发的定时器让它一直转
            let keepAlive = CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, 0, 0, 0) { _ in }
            CFRunLoopAddTimer(CFRunLoopGetCurrent(), keepAlive, .commonModes)
            self.ready.signal()
            CFRunLoopRun()
        }
        thread.name = "com.jack.knot.event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    /// 在监听线程上执行（不等它执行完）
    func perform(_ block: @escaping @Sendable () -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }

    func add(_ source: CFRunLoopSource) {
        guard let runLoop else { return }
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CFRunLoopWakeUp(runLoop)
    }

    func remove(_ source: CFRunLoopSource) {
        guard let runLoop else { return }
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFRunLoopWakeUp(runLoop)
    }
}
