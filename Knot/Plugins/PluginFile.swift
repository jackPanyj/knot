import Foundation

/// 插件文件夹里的一个脚本。文件名约定：名字.刷新间隔.扩展名（ai-usage.5m.py）
struct PluginFile: Equatable, Identifiable, Sendable {
    let url: URL
    var name: String { url.lastPathComponent }
    var id: String { name }
    var interval: TimeInterval { Self.interval(of: name) }

    static let folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/knot/widgets")
    static let skippedExtensions: Set<String> = ["md", "json", "txt", "log", "bak"]

    /// 默认 5 分钟，最短 10 秒
    static func interval(of name: String) -> TimeInterval {
        let parts = name.split(separator: ".")
        guard parts.count >= 3, let token = parts.dropLast().last, let unit = token.last,
              let n = Double(token.dropLast()) else { return 300 }
        let mult: Double
        switch unit {
        case "s": mult = 1
        case "m": mult = 60
        case "h": mult = 3600
        case "d": mult = 86_400
        default: return 300
        }
        return max(n * mult, 10)
    }

    static func discover(in dir: URL = folder) -> [PluginFile] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return items
            .filter { url in
                let n = url.lastPathComponent
                guard !n.hasPrefix("."), !n.hasPrefix("_"), !skippedExtensions.contains(url.pathExtension.lowercased()) else { return false }
                return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
            .map { PluginFile(url: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// 有可执行权限就直接跑；没有就按扩展名找解释器
    var command: [String] {
        if FileManager.default.isExecutableFile(atPath: url.path) { return [url.path] }
        switch url.pathExtension.lowercased() {
        case "py": return ["/usr/bin/env", "python3", url.path]
        case "js", "mjs": return ["/usr/bin/env", "node", url.path]
        case "rb": return ["/usr/bin/env", "ruby", url.path]
        default: return ["/bin/bash", url.path]
        }
    }
}
