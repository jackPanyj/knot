import Foundation

/// 2026-12-14 改名 Jack Tools → Knot（bundle id com.jack.tools → com.jack.knot）：
/// 第一次启动时把旧设置、旧数据目录、旧插件目录搬过来。钥匙串里当时没有存 key，不用搬。
enum LegacyMigration {
    static let oldBundleID = "com.jack.tools"
    /// 检查过一次了（全新安装也会记上，不能用来判断是不是老用户）
    static let doneKey = "migratedFromJackTools"
    /// 真的搬过旧设置：从 Jack Tools 用过来的老用户
    static let copiedKey = "copiedFromJackTools"

    /// 只在 App 启动最开始跑一次（要早于 AppSettings 读设置、插件安装器检查文件夹）
    static func run() {
        let fm = FileManager.default
        _ = migrateDefaults(old: UserDefaults.standard.persistentDomain(forName: oldBundleID), into: .standard)
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        _ = moveDirectory(from: support.appendingPathComponent("Jack Tools"), to: support.appendingPathComponent("Knot"))
        let config = fm.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        _ = moveDirectory(from: config.appendingPathComponent("jack-tools"), to: config.appendingPathComponent("knot"))
    }

    /// 旧设置逐项拷过来（新的里已有的不覆盖），只做一次。返回这次有没有拷
    @discardableResult
    static func migrateDefaults(old: [String: Any]?, into defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: doneKey) else { return false }
        defaults.set(true, forKey: doneKey)
        guard let old, !old.isEmpty else { return false }
        for (key, value) in old where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: copiedKey)
        return true
    }

    /// 旧目录在、新目录不在时整个挪过去（会先建好新目录的上级）
    @discardableResult
    static func moveDirectory(from old: URL, to new: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return false }
        do {
            try fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: old, to: new)
            return true
        } catch {
            knotLog("migrate \(old.path) failed: \(error)", level: "error")
            return false
        }
    }
}
