import Testing
import Foundation
import Carbon.HIToolbox
@testable import Knot

@MainActor
struct AppSettingsTests {
    private func freshDefaults() -> UserDefaults {
        let name = "jacktools.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func defaults() {
        let s = AppSettings(defaults: freshDefaults())
        #expect(s.hotkeys[.capture] == KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey)))
        #expect(s.hotkeys[.selectionTranslate] == KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey)))
        #expect(s.hotkeys[.captureTranslate] == KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(optionKey)))
        #expect(s.hotkeys[.inputTranslate] == KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey)))
        #expect(s.hotkeys[.clipboard] == KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey)))
        #expect(s.clipboardMaxItems == 1000)
        #expect(s.clipboardMaxDays == 30)
        for id in ["com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password", "com.bitwarden.desktop"] {
            #expect(s.clipboardExcludedBundleIDs.contains(id))
        }
        #expect(s.saveDirectory == FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        #expect(s.captureWindowShadow == false)
        #expect(s.clipboardPaused == false)
    }

    @Test func defaultTranslationServicesAreAppleAndClaude() {
        let s = AppSettings(defaults: freshDefaults())
        #expect(s.translationServices.map(\.kind) == [.apple, .ai])
        #expect(s.translationServices.allSatisfy { $0.enabled })
        #expect(s.translationServices[1].model == "haiku")
    }

    /// 不再提供 Google 翻译：老用户存着的那一项启动时去掉，别的不动
    @Test func savedGoogleServiceIsDropped() throws {
        let d = freshDefaults()
        let old = [TranslationServiceConfig(kind: .apple, name: "系统翻译"), TranslationServiceConfig(kind: .google, name: "Google 翻译")]
        d.set(try JSONEncoder().encode(old), forKey: "translationServices")
        let s = AppSettings(defaults: d)
        #expect(!s.translationServices.contains { $0.kind == .google })
        #expect(s.translationServices.first?.id == old[0].id)
    }

    @Test func changesPersist() {
        let d = freshDefaults()
        let s = AppSettings(defaults: d)
        s.clipboardMaxItems = 50
        s.hotkeys[.clipboard] = KeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey))
        let reloaded = AppSettings(defaults: d)
        #expect(reloaded.clipboardMaxItems == 50)
        #expect(reloaded.hotkeys[.clipboard]?.display == "⌥C")
    }
}

@MainActor
struct LauncherHotkeyDefaultTests {
    /// 新用户默认 ⌥Space（⌘Space 一般被 Spotlight 占着），和 Raycast、Alfred 一样
    @Test func launcherDefaultsToOptionSpace() {
        #expect(AppSettings.defaultHotkeys[.launcher]?.display == "⌥Space")
        let d = UserDefaults(suiteName: "knot-hk-new-\(UUID())")!
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌥Space")
    }

    /// 老用户没改过快捷键的，保留原来的 ⌘Space，不偷偷换掉
    @Test func existingUserKeepsCommandSpace() {
        let d = UserDefaults(suiteName: "knot-hk-old-\(UUID())")!
        LegacyMigration.migrateDefaults(old: ["launchAtLogin": true], into: d)
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌘Space")
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌘Space")   // 存下来了
    }

    /// 全新安装：启动时的迁移没有东西可搬，不能当成老用户；用过启动器以后再启动也还是 ⌥Space
    @Test func freshInstallStaysOnOptionSpace() {
        let d = UserDefaults(suiteName: "knot-hk-fresh-\(UUID())")!
        LegacyMigration.migrateDefaults(old: nil, into: d)
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌥Space")
        d.set(Data("{}".utf8), forKey: "launcherUsage")
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌥Space")
    }

    /// 更早的版本用过启动器、没改过快捷键的：保留 ⌘Space
    @Test func earlierUserWithUsageKeepsCommandSpace() {
        let d = UserDefaults(suiteName: "knot-hk-usage-\(UUID())")!
        d.set(Data("{}".utf8), forKey: "launcherUsage")
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌘Space")
    }
}

/// 去掉某个功能后，存着的快捷键里还会有它的动作名
@MainActor
struct RemovedHotkeyActionTests {
    private func defaults(_ json: String) -> UserDefaults {
        let name = "knot.hotkeys.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        d.set(Data(json.utf8), forKey: "hotkeys")
        return d
    }

    /// 只跳过不认识的那个，其他自己设的都留着（整体解码的话会全部变回默认）
    @Test func unknownActionKeepsTheRest() {
        let d = defaults(#"["toggleMenuBarItems",{"keyCode":11,"modifiers":4352},"capture",{"keyCode":7,"modifiers":6912},"pickColor",{"keyCode":8,"modifiers":2048}]"#)
        let s = AppSettings(defaults: d)
        #expect(s.hotkeys[.capture] == KeyCombo(keyCode: 7, modifiers: 6912))
        #expect(s.hotkeys[.pickColor] == KeyCombo(keyCode: 8, modifiers: 2048))
        #expect(s.hotkeys[.record] == AppSettings.defaultHotkeys[.record])
        #expect(s.hotkeys.count == AppSettings.defaultHotkeys.count + 1)
    }

    /// 以后再去掉别的动作也一样
    @Test func anyUnknownNameIsSkipped() {
        let s = AppSettings(defaults: defaults(#"["capture",{"keyCode":7,"modifiers":6912},"somethingRemoved",{"keyCode":1,"modifiers":256}]"#))
        #expect(s.hotkeys[.capture] == KeyCombo(keyCode: 7, modifiers: 6912))
    }

    /// 存回去再读，一个不少
    @Test func roundTrips() {
        let d = defaults("[]")
        let s = AppSettings(defaults: d)
        s.hotkeys[.pickColor] = KeyCombo(keyCode: 8, modifiers: 2048)
        #expect(AppSettings(defaults: d).hotkeys == s.hotkeys)
    }

    /// 数据坏了：用默认的
    @Test func brokenDataFallsBackToDefaults() {
        #expect(AppSettings(defaults: defaults(#"{"capture":1"#)).hotkeys[.capture] == AppSettings.defaultHotkeys[.capture])
    }
}
