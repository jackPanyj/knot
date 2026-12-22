import Foundation

/// 安装命令行工具 `knot` 和给 AI 用的技能说明。
/// 装的是一个两行的小脚本而不是软链接：软链接启动时 App 认不出自己的 bundle（读不到资源和设置），
/// 脚本用完整路径 exec，并带上 KNOT_CLI=1 让不带参数的 `knot` 也打印帮助、不开界面。
enum CLIInstaller {
    static let defaultCandidates = [URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")]
    static var claudeSkillsDirectory: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/skills") }

    static func script(for executable: URL) -> String {
        """
        #!/bin/sh
        # Knot 的命令行（设置 → 通用 → 命令行工具 安装）。卸载：删掉这个文件即可
        KNOT_CLI=1 exec "\(executable.path)" "$@"

        """
    }

    /// 写进第一个存在且可写的目录；都写不进去返回 nil（界面再请求管理员权限）
    static func install(executable: URL, candidates: [URL] = defaultCandidates, fm: FileManager = .default) -> URL? {
        for dir in candidates {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue, fm.isWritableFile(atPath: dir.path) else { continue }
            let dest = dir.appendingPathComponent("knot")
            if isForeign(dest) { continue }
            do {
                if fm.fileExists(atPath: dest.path) || (try? fm.destinationOfSymbolicLink(atPath: dest.path)) != nil {
                    try fm.removeItem(at: dest)
                }
                try script(for: executable).write(to: dest, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
                return dest
            } catch { continue }
        }
        return nil
    }

    /// 那里已经有一个不是我们装的 knot（别的软件的命令）：不能覆盖
    static func isForeign(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        return (try? Data(contentsOf: url, options: .mappedIfSafe))?.range(of: Data("KNOT_CLI=1".utf8)) == nil
    }

    /// 已经装了的位置（是我们写的脚本才算）
    static func installed(in candidates: [URL] = defaultCandidates) -> URL? {
        candidates.map { $0.appendingPathComponent("knot") }.first { url in
            (try? String(contentsOf: url, encoding: .utf8))?.contains("KNOT_CLI=1") == true
        }
    }

    /// 普通权限写不进去时：弹系统密码框，装到 /usr/local/bin
    @MainActor static func installWithAdmin(executable: URL) -> URL? {
        guard !isForeign(URL(fileURLWithPath: "/usr/local/bin/knot")) else { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("knot-cli-\(UUID().uuidString)")
        guard (try? script(for: executable).write(to: tmp, atomically: true, encoding: .utf8)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: tmp) }
        let shell = "mkdir -p /usr/local/bin && cp '\(tmp.path)' /usr/local/bin/knot && chmod 755 /usr/local/bin/knot"
        let source = "do shell script \"\(shell)\" with administrator privileges"
        var err: NSDictionary?
        _ = NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err { knotLog("cli install failed \(err[NSAppleScript.errorNumber] ?? "")") }
        return installed(in: [URL(fileURLWithPath: "/usr/local/bin")])
    }

    // MARK: - AI 技能

    /// App 里带的 SKILL.md（仓库里的 skill/SKILL.md）
    static var skillText: String? {
        Bundle.main.url(forResource: "SKILL", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    enum SkillError: LocalizedError {
        case missing
        var errorDescription: String? { String(localized: "App 里没找到 SKILL.md") }
    }

    /// 装到 <skillsDir>/knot/SKILL.md（Claude Code 默认 ~/.claude/skills）
    @discardableResult
    static func installSkill(into skillsDir: URL, fm: FileManager = .default) throws -> URL {
        guard let text = skillText else { throw SkillError.missing }
        let dir = skillsDir.appendingPathComponent("knot")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("SKILL.md")
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    static func skillInstalled(in skillsDir: URL = claudeSkillsDirectory) -> Bool {
        FileManager.default.fileExists(atPath: skillsDir.appendingPathComponent("knot/SKILL.md").path)
    }
}
