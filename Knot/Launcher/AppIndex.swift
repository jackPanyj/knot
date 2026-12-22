import AppKit

struct AppEntry: Identifiable, Hashable, Sendable {
    let name: String
    let url: URL
    let bundleID: String?
    /// 用来匹配的字符串：显示名、文件名、拼音全拼和首字母
    let keys: [String]
    var id: String { url.path }

    static func keys(name: String, fileName: String) -> [String] {
        var keys = [name]
        if fileName != name { keys.append(fileName) }
        for k in [name, fileName] where FuzzyMatcher.containsCJK(k) {
            for p in FuzzyMatcher.readings(k).map(FuzzyMatcher.pinyin) {
                for key in [p.full, p.initials] where !keys.contains(key) { keys.append(key) }
            }
        }
        return keys
    }

    static func bestScore(query: String, keys: [String]) -> Int? {
        keys.compactMap { FuzzyMatcher.score(query: query, candidate: $0) }.max()
    }
}

/// 扫描常见的 App 目录
enum AppIndex {
    static let directories = [
        "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
        "/System/Library/CoreServices/Applications",
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
    ]

    static func scan(directories: [String] = AppIndex.directories) -> [AppEntry] {
        var seen = Set<String>()
        var out: [AppEntry] = []
        let fm = FileManager.default
        var dirs = directories
        if fm.fileExists(atPath: "/System/Library/CoreServices/Finder.app") {
            out.append(entry(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")))
            seen.insert(key(out[0]))
        }
        while let dir = dirs.first {
            dirs.removeFirst()
            // 不用 .skipsHiddenFiles：/Applications/Safari.app 是带隐藏标记的符号链接，会被一起跳过
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: []) else { continue }
            for url in items where !url.lastPathComponent.hasPrefix(".") {
                if url.pathExtension == "app" {
                    let e = entry(url)
                    if seen.insert(key(e)).inserted { out.append(e) }
                } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          !directories.contains(url.path), url.pathComponents.count - URL(fileURLWithPath: dir).pathComponents.count == 1,
                          dir == "/Applications" {
                    // /Applications 下的子文件夹（如「Microsoft Office」）再看一层
                    dirs.append(url.path)
                }
            }
        }
        return out
    }

    /// 同一个 App 的两份副本只留一个；bundle ID 一样但名字不同的是两个版本（比如正式版和测试版），都要留
    private static func key(_ e: AppEntry) -> String { (e.bundleID ?? e.url.path) + "|" + e.name }

    private static func entry(_ url: URL) -> AppEntry {
        let fileName = url.deletingPathExtension().lastPathComponent
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        // /Applications/Safari.app 这类是指向 Cryptex 的符号链接，要解开才能读到 bundle
        let bundleID = Bundle(url: url.resolvingSymlinksInPath())?.bundleIdentifier
        return AppEntry(name: name, url: url, bundleID: bundleID, keys: AppEntry.keys(name: name, fileName: fileName))
    }
}
