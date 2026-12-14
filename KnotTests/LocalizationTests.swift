import Testing
import Foundation
@testable import Knot

@MainActor
struct AppLanguageTests {
    /// 选语言 = 写本 App 的 AppleLanguages；跟随系统 = 删掉
    @Test func writesAppleLanguages() {
        let d = UserDefaults(suiteName: "knot-lang-\(UUID())")!
        let s = AppSettings(defaults: d)
        #expect(s.appLanguage == .system)
        s.appLanguage = .english
        #expect(d.stringArray(forKey: "AppleLanguages") == ["en"])
        #expect(AppSettings(defaults: d).appLanguage == .english)
        s.appLanguage = .chinese
        #expect(d.stringArray(forKey: "AppleLanguages") == ["zh-Hans"])
        s.appLanguage = .system
        #expect(d.object(forKey: "AppleLanguages") == nil || d.stringArray(forKey: "AppleLanguages") != ["en"])
        #expect(AppSettings(defaults: d).appLanguage == .system)
    }
}

struct LocalizationCoverageTests {
    /// 编译出来的英文表里，每个中文 key 都要有英文（不是原样的中文）
    @Test func englishCoversAllKeys() throws {
        let app = Bundle(for: AppSettings.self)
        let en = try #require(app.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        let zh = try #require(app.path(forResource: "zh-Hans", ofType: "lproj").flatMap(Bundle.init(path:)))
        let keys = try #require(NSDictionary(contentsOfFile: zh.path(forResource: "Localizable", ofType: "strings") ?? "") as? [String: String])
        #expect(keys.count > 300)
        let han = try NSRegularExpression(pattern: "[\\u4e00-\\u9fff]")
        var missing: [String] = []
        for k in keys.keys {
            let v = en.localizedString(forKey: k, value: "\u{0}", table: "Localizable")
            if v == "\u{0}" || han.firstMatch(in: v, range: NSRange(v.startIndex..., in: v)) != nil { missing.append(k) }
        }
        #expect(missing.isEmpty, "缺英文：\(missing.sorted().prefix(20))")
        #expect(en.localizedString(forKey: "截图", value: nil, table: "Localizable") == "Screenshot")
    }
}

struct EnglishPluralTests {
    /// 英文单复数：1 Account / 3 Accounts，不能出现 "1 Accounts"
    @Test func accountCounts() throws {
        let app = Bundle(for: AppSettings.self)
        let en = try #require(app.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        let locale = Locale(identifier: "en")
        func f(_ key: String, _ args: CVarArg...) -> String {
            String(format: en.localizedString(forKey: key, value: nil, table: "Localizable"), locale: locale, arguments: args)
        }
        #expect(f("%lld 个账号", 1) == "1 Account")
        #expect(f("%lld 个账号", 3) == "3 Accounts")
        #expect(f("已添加 %lld 个账号", 1) == "Added 1 account")
        #expect(f("已添加 %lld 个账号", 3) == "Added 3 accounts")
        #expect(f("已添加 %lld 个账号，可以接着扫下一张", 1) == "Added 1 account. You can scan the next one.")
        #expect(f("%@ 等 %lld 个账号", "GitHub", 3) == "GitHub (3 accounts)")
    }
}
