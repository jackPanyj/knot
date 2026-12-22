import Foundation

/// Knot 自己的运行日志：~/Library/Logs/Knot/knot.log，超过上限就挪成 knot.1.log 重新写（最多留两份）。
/// 只记事件和错误，不记剪贴板内容、输入的文字这类隐私。反馈问题时一起打包。
final class AppLog: @unchecked Sendable {
    /// 跑测试时写到临时目录，免得测试里的假数据混进用户的日志
    static let shared = AppLog(directory: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        ? FileManager.default.temporaryDirectory.appendingPathComponent("knot-test-logs")
        : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Knot"))

    let directory: URL
    private let maxBytes: Int
    private let queue = DispatchQueue(label: "knot.log")
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    init(directory: URL, maxBytes: Int = 512 * 1024) {
        self.directory = directory
        self.maxBytes = maxBytes
    }

    var file: URL { directory.appendingPathComponent("knot.log") }

    func write(_ message: String, level: String = "info") {
        let line = "\(stamp.string(from: Date())) [\(level)] \(message)\n"
        queue.async { [self] in
            let fm = FileManager.default
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let size = (try? fm.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            if size + line.utf8.count > maxBytes, size > 0 {
                let old = directory.appendingPathComponent("knot.1.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: file, to: old)
            }
            if let h = try? FileHandle(forWritingTo: file) {
                // 用会抛错的写法：旧接口在硬盘满时抛 ObjC 异常，接不住，整个 App 会崩
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: Data(line.utf8))
                try? h.close()
            } else {
                try? Data(line.utf8).write(to: file)
            }
        }
    }

    /// 等前面的都写完（测试、打包反馈前用）
    func flush() { queue.sync {} }
}

/// 记一条日志（同时打到系统日志，方便在「控制台」里看）
func knotLog(_ message: String, level: String = "info") {
    NSLog("Knot: %@", message)
    AppLog.shared.write(message, level: level)
}
