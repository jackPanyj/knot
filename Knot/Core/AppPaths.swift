import Foundation

enum AppPaths {
    /// ~/Library/Application Support/Knot/
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Knot")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var clipboard: URL { support.appendingPathComponent("clipboard") }
    /// Claude 命令行的工作目录：一个空目录，避免读到任何项目的 CLAUDE.md
    static var claudeCwd: URL {
        let dir = support.appendingPathComponent("claude-cwd")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
