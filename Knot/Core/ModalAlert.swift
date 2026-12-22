import AppKit

/// 在 Task 或主队列的回调里弹窗。直接 runModal 会占着主队列不放，弹窗开着时其他 Task、主队列回调全停住
/// （录屏收尾、字幕、番茄钟……）；改成从 RunLoop 里弹，主队列照常跑。菜单、按钮里直接 runModal 没有这个问题
@MainActor
enum ModalAlert {
    static func run<T: Sendable>(_ body: @escaping @MainActor () -> T) async -> T {
        await withCheckedContinuation { c in
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { c.resume(returning: body()) } }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }

    @discardableResult
    static func show(_ alert: NSAlert) async -> NSApplication.ModalResponse { await run { alert.runModal() } }
}
