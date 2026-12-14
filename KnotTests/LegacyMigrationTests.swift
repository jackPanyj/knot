import Testing
import Foundation
@testable import Knot

/// 改名 Jack Tools → Knot：旧设置、旧数据目录、旧插件目录搬到新位置
struct LegacyMigrationTests {
    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-mig-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func copiesOldDefaultsOnce() {
        let d = UserDefaults(suiteName: "knot-mig-\(UUID().uuidString)")!
        d.set("keep", forKey: "already")
        #expect(LegacyMigration.migrateDefaults(old: ["quickAIModel": "x", "already": "old", "launchAtLogin": true], into: d))
        #expect(d.string(forKey: "quickAIModel") == "x")
        #expect(d.string(forKey: "already") == "keep")      // 新的不被旧的覆盖
        #expect(d.bool(forKey: "launchAtLogin"))
        // 第二次不再搬（用户之后删掉的设置不会被旧值补回来）
        d.removeObject(forKey: "quickAIModel")
        #expect(!LegacyMigration.migrateDefaults(old: ["quickAIModel": "x"], into: d))
        #expect(d.string(forKey: "quickAIModel") == nil)
    }

    @Test func noOldDefaultsStillMarksDone() {
        let d = UserDefaults(suiteName: "knot-mig-\(UUID().uuidString)")!
        #expect(!LegacyMigration.migrateDefaults(old: nil, into: d))
        #expect(!LegacyMigration.migrateDefaults(old: ["a": 1], into: d))
        #expect(d.object(forKey: "a") == nil)
    }

    @Test func movesDirectoryWhenNewMissing() throws {
        let root = tempDir()
        let old = root.appendingPathComponent("Jack Tools"), new = root.appendingPathComponent("Knot")
        try FileManager.default.createDirectory(at: old.appendingPathComponent("clipboard"), withIntermediateDirectories: true)
        try Data("1".utf8).write(to: old.appendingPathComponent("clipboard/a.json"))
        #expect(LegacyMigration.moveDirectory(from: old, to: new))
        #expect(FileManager.default.fileExists(atPath: new.appendingPathComponent("clipboard/a.json").path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test func keepsExistingNewDirectory() throws {
        let root = tempDir()
        let old = root.appendingPathComponent("old"), new = root.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        #expect(!LegacyMigration.moveDirectory(from: old, to: new))
        #expect(FileManager.default.fileExists(atPath: old.path))
        #expect(!LegacyMigration.moveDirectory(from: root.appendingPathComponent("missing"), to: root.appendingPathComponent("x")))
    }

    /// 新位置的父目录（~/.config）可能不存在
    @Test func createsParentOfNewDirectory() throws {
        let root = tempDir()
        let old = root.appendingPathComponent("a/jack-tools"), new = root.appendingPathComponent("b/c/knot")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        #expect(LegacyMigration.moveDirectory(from: old, to: new))
        #expect(FileManager.default.fileExists(atPath: new.path))
    }
}

struct KnotIdentityTests {
    @Test func identifiersRenamed() {
        #expect(Bundle.main.bundleIdentifier == "com.jack.knot")
        #expect(Keychain.service == "com.jack.knot")
        #expect(AppPaths.support.lastPathComponent == "Knot")
        #expect(PluginFile.folder.path.hasSuffix("/.config/knot/widgets"))
        #expect(ClipboardFilter.ownMarkerType == "com.jack.knot.transient")
    }
}
