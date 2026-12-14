import Testing
import Foundation
@testable import Knot

struct UpdateCheckerTests {
    @Test func versionCompare() {
        #expect(UpdateChecker.isNewer("v0.2.0", than: "0.1.0"))
        #expect(UpdateChecker.isNewer("0.1.10", than: "0.1.9"))
        #expect(UpdateChecker.isNewer("1.0", than: "0.9.9"))
        #expect(UpdateChecker.isNewer("0.1.1", than: "0.1"))
        #expect(!UpdateChecker.isNewer("0.1.0", than: "0.1.0"))
        #expect(!UpdateChecker.isNewer("v0.1", than: "0.1.0"))
        #expect(!UpdateChecker.isNewer("0.1.0", than: "0.2.0"))
        #expect(!UpdateChecker.isNewer("garbage", than: "0.1.0"))
    }

    /// GitHub releases/latest 的返回：取版本号、说明、DMG 下载地址
    @Test func parsesRelease() throws {
        let json = #"""
        {"tag_name":"v0.2.0","html_url":"https://github.com/jackPanyj/knot/releases/tag/v0.2.0","body":"- 长截图\n- 钉图增强",
         "draft":false,"prerelease":false,
         "assets":[{"name":"notes.txt","browser_download_url":"https://x/notes.txt"},
                   {"name":"Knot-0.2.0.dmg","browser_download_url":"https://github.com/jackPanyj/knot/releases/download/v0.2.0/Knot-0.2.0.dmg"}]}
        """#
        let r = try UpdateChecker.parse(Data(json.utf8))
        #expect(r.version == "0.2.0")
        #expect(r.notes == "- 长截图\n- 钉图增强")
        #expect(r.dmgURL?.lastPathComponent == "Knot-0.2.0.dmg")
        #expect(r.pageURL.absoluteString.hasSuffix("/v0.2.0"))
    }

    @Test func decision() {
        let r = UpdateChecker.Release(version: "0.2.0", notes: "", pageURL: URL(string: "https://x")!, dmgURL: nil)
        #expect(UpdateChecker.decide(r, current: "0.1.0", skipped: nil) == .available)
        #expect(UpdateChecker.decide(r, current: "0.1.0", skipped: "0.2.0") == .skipped)
        #expect(UpdateChecker.decide(r, current: "0.2.0", skipped: nil) == .upToDate)
    }

    /// 自动检查一天最多一次
    @Test func autoCheckOncePerDay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(UpdateChecker.isDue(lastCheck: nil, now: now))
        #expect(!UpdateChecker.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(UpdateChecker.isDue(lastCheck: now.addingTimeInterval(-86_400 - 1), now: now))
    }

    @MainActor @Test func settingsDefaults() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-upd-\(UUID())")!)
        #expect(s.autoCheckUpdates)
        #expect(s.skippedUpdateVersion == nil)
    }
}
