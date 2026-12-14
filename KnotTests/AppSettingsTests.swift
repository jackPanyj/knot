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

    @Test func defaultTranslationServicesAreAppleGoogleAndClaude() {
        let s = AppSettings(defaults: freshDefaults())
        #expect(s.translationServices.map(\.kind) == [.apple, .google, .ai])
        #expect(s.translationServices.allSatisfy { $0.enabled })
        #expect(s.translationServices[2].model == "haiku")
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
        d.set(true, forKey: "migratedFromJackTools")
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌘Space")
        #expect(AppSettings(defaults: d).hotkeys[.launcher]?.display == "⌘Space")   // 存下来了
    }
}
