import AppKit

/// 启动器里的一个文件或文件夹
struct FileHit: Equatable, Hashable, Sendable {
    let url: URL
    let isDirectory: Bool

    /// 家目录写成 ~
    func displayPath(home: String = NSHomeDirectory()) -> String {
        let p = url.path
        return p == home ? "~" : p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p
    }
}

/// 输入以 / 或 ~ 开头当路径：路径本身存在排第一，后面是同目录下以最后一段开头的（像终端补全）
enum PathQuery {
    static let limit = 12

    static func isPath(_ q: String) -> Bool { q.hasPrefix("/") || q.hasPrefix("~") }

    /// 在外接盘、网络盘上：盘在休眠或断线时列目录会卡很久
    static func maySlow(_ q: String) -> Bool { q.hasPrefix("/Volumes/") || q.hasPrefix("/Network/") }

    static func expand(_ q: String, home: String) -> String {
        q == "~" ? home : q.hasPrefix("~/") ? home + q.dropFirst(1) : q
    }

    static func hits(_ q: String, home: String = NSHomeDirectory(), fm: FileManager = .default) -> [FileHit] {
        let p = expand(q, home: home)
        var out: [FileHit] = []
        var isDir: ObjCBool = false
        let trimmed = p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p
        if fm.fileExists(atPath: trimmed, isDirectory: &isDir) {
            out.append(FileHit(url: URL(fileURLWithPath: trimmed), isDirectory: isDir.boolValue))
        }
        let dir: String, prefix: String
        if p.hasSuffix("/") {
            dir = p; prefix = ""
        } else {
            dir = (p as NSString).deletingLastPathComponent
            prefix = (p as NSString).lastPathComponent
        }
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return out }
        // 智能大小写：打了大写就区分大小写（/D → Desktop、Downloads），全小写就不区分
        let exact = prefix != prefix.lowercased()
        let lower = prefix.lowercased()
        let matches = names
            .filter { (prefix.hasPrefix(".") || !$0.hasPrefix(".")) && $0 != prefix
                && (exact ? $0.hasPrefix(prefix) : $0.lowercased().hasPrefix(lower)) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        for name in matches.prefix(limit - out.count) {
            let path = (dir as NSString).appendingPathComponent(name)
            var d: ObjCBool = false
            fm.fileExists(atPath: path, isDirectory: &d)
            out.append(FileHit(url: URL(fileURLWithPath: path), isDirectory: d.boolValue))
        }
        return out
    }

    /// 按 Tab 补全成什么：用户用了 ~ 就继续写 ~；文件夹后面加 /
    static func completion(for hit: FileHit, query: String, home: String = NSHomeDirectory()) -> String {
        var s = query.hasPrefix("~") ? hit.displayPath(home: home) : hit.url.path
        if hit.isDirectory, !s.hasSuffix("/") { s += "/" }
        return s
    }
}

/// 按文件名搜文件：用系统 Spotlight 的索引（NSMetadataQuery），最近用过的排前面
@MainActor
final class SpotlightSearch {
    static let limit = 6
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?
    private var pending: DispatchWorkItem?

    /// 库、缓存、node_modules、废纸篓、隐藏目录里的不要
    nonisolated static func keep(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        if parts.contains(where: { $0.hasPrefix(".") }) { return false }
        let noise: Set<Substring> = ["Library", "node_modules", "DerivedData", "Pods", "build"]
        return !parts.contains(where: noise.contains)
    }

    /// 停 150 毫秒没再打字才去搜；新的搜索会取消旧的
    func search(_ text: String, done: @escaping ([FileHit]) -> Void) {
        pending?.cancel()
        stop()
        let work = DispatchWorkItem { [weak self] in self?.start(text, done: done) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func start(_ text: String, done: @escaping ([FileHit]) -> Void) {
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(text)*")
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false),
                             NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        // 通知在主线程回来（queue: .main），这里只是让编译器放心
        nonisolated(unsafe) let mq = q
        nonisolated(unsafe) let finish = done
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                mq.disableUpdates()
                var hits: [FileHit] = []
                for i in 0..<mq.resultCount where hits.count < Self.limit {
                    guard let item = mq.result(at: i) as? NSMetadataItem,
                          let path = item.value(forAttribute: NSMetadataItemPathKey) as? String, Self.keep(path) else { continue }
                    let type = item.value(forAttribute: NSMetadataItemContentTypeKey) as? String
                    hits.append(FileHit(url: URL(fileURLWithPath: path), isDirectory: type == "public.folder"))
                }
                self?.stop()
                finish(hits)
            }
        }
        query = q
        q.start()
    }

    private func stop() {
        query?.stop()
        query = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }
}
