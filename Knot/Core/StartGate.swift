import Foundation

/// 分几步异步启动的东西（字幕、长截图）：启动到一半被叫停时，已经起来的那一步要撤掉，后面的不再继续
@MainActor
final class StartGate {
    private(set) var isStopped = false

    func stop() { isStopped = true }

    func step<T>(_ run: () async throws -> T, undo: (T) async -> Void = { _ in }) async throws -> T {
        if isStopped { throw CancellationError() }
        let value = try await run()
        if isStopped {
            await undo(value)
            throw CancellationError()
        }
        return value
    }
}
