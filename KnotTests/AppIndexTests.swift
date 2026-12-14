import Foundation
import Testing
@testable import Knot

struct AppIndexTests {
    @Test func scanFindsSystemApps() {
        let apps = AppIndex.scan()
        #expect(apps.count > 20)
        #expect(apps.contains { $0.bundleID == "com.apple.finder" })
        #expect(apps.contains { $0.bundleID == "com.apple.Safari" })
        // 不重复
        let ids = apps.compactMap(\.bundleID)
        #expect(Set(ids).count == ids.count)
        // 系统设置能用英文文件名搜到
        let settings = apps.first { $0.bundleID == "com.apple.systempreferences" }
        #expect(settings.map { AppEntry.bestScore(query: "system", keys: $0.keys) != nil } == true)
    }
}

struct AppIndexLocalizationTests {
    /// 系统语言是中文时，系统 App 要用中文名入索引（拼音能搜到）
    @Test func chineseNamesIndexedWhenSystemIsChinese() throws {
        guard Locale.preferredLanguages.first?.hasPrefix("zh") == true else { return }
        let notes = try #require(AppIndex.scan().first { $0.bundleID == "com.apple.Notes" })
        #expect(notes.keys.contains("bwl"))
        #expect(notes.keys.contains("Notes"))
    }
}
