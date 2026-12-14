import Foundation

/// 第一次启动时把自带的示例插件装进插件文件夹；文件夹已经存在就不碰（用户可能改过或删过）
enum PluginInstaller {
    static var bundledDefaults: URL? { Bundle.main.url(forResource: "DefaultWidgets", withExtension: nil) }

    @discardableResult
    static func installDefaultsIfNeeded(into folder: URL = PluginFile.folder, from source: URL? = bundledDefaults) throws -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: folder.path), let source else { return false }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in try fm.contentsOfDirectory(atPath: source.path) where !name.hasPrefix(".") {
            let dst = folder.appendingPathComponent(name)
            try fm.copyItem(at: source.appendingPathComponent(name), to: dst)
            if !PluginFile.skippedExtensions.contains(dst.pathExtension.lowercased()) {
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dst.path)
            }
        }
        return true
    }
}
