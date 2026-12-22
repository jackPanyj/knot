import Testing
import Foundation
import CoreImage
@testable import Knot

struct Base32Tests {
    @Test func decodes() {
        #expect(Base32.decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ") == Data("12345678901234567890".utf8))
        // 小写、空格、补齐的 = 都能容忍（谷歌给的密钥常是 4 个一组带空格）
        #expect(Base32.decode("gezd gnbv gy3t qojq gezd gnbv gy3t qojq") == Data("12345678901234567890".utf8))
        #expect(Base32.decode("MZXW6===") == Data("foo".utf8))
        #expect(Base32.decode("1!") == nil)
        #expect(Base32.decode("") == nil)
    }
}

struct TOTPCodeTests {
    /// RFC 6238 附录 B 的测试向量（8 位）
    @Test func rfc6238Vectors() {
        let s1 = Data("12345678901234567890".utf8)
        let s256 = Data("12345678901234567890123456789012".utf8)
        let s512 = Data("1234567890123456789012345678901234567890123456789012345678901234".utf8)
        for (t, sha1, sha256, sha512) in [(59.0, "94287082", "46119246", "90693936"),
                                          (1111111109, "07081804", "68084774", "25091201"),
                                          (2000000000, "69279037", "90698825", "38618901")] {
            let d = Date(timeIntervalSince1970: t)
            #expect(TOTP.code(secret: s1, at: d, digits: 8, algorithm: .sha1) == sha1)
            #expect(TOTP.code(secret: s256, at: d, digits: 8, algorithm: .sha256) == sha256)
            #expect(TOTP.code(secret: s512, at: d, digits: 8, algorithm: .sha512) == sha512)
        }
    }

    @Test func sixDigitsAndRemaining() {
        let s = Data("12345678901234567890".utf8)
        #expect(TOTP.code(secret: s, at: Date(timeIntervalSince1970: 59), digits: 6, algorithm: .sha1) == "287082")
        #expect(TOTP.remaining(at: Date(timeIntervalSince1970: 59), period: 30) == 1)
        #expect(TOTP.remaining(at: Date(timeIntervalSince1970: 60), period: 30) == 30)
    }
}

struct OTPImportTests {
    @Test func otpauthURI() throws {
        let a = try #require(OTPImport.parse("otpauth://totp/GitHub:alice%40example.com?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=GitHub").first)
        #expect(a.issuer == "GitHub" && a.name == "alice@example.com")
        #expect(a.secret == Data("12345678901234567890".utf8))
        #expect(a.digits == 6 && a.period == 30 && a.algorithm == .sha1)
        let b = try #require(OTPImport.parse("otpauth://totp/Acme?secret=GEZDGNBVGY3TQOJQ&digits=8&period=60&algorithm=SHA256").first)
        #expect(b.issuer == "" && b.name == "Acme" && b.digits == 8 && b.period == 60 && b.algorithm == .sha256)
        #expect(OTPImport.parse("otpauth://hotp/X?secret=GEZDGNBVGY3TQOJQ&counter=1").isEmpty)   // 只支持基于时间的
        #expect(OTPImport.parse("otpauth://totp/X?secret=!!").isEmpty)
    }

    /// 只给了密钥（手动输入）
    @Test func bareSecret() throws {
        let a = try #require(OTPImport.parse("gezd gnbv gy3t qojq").first)
        #expect(a.secret == Data("1234567890".utf8) && a.name.isEmpty)
        #expect(OTPImport.parse("hello world").isEmpty)
    }

    /// 谷歌验证器「导出账号」二维码：otpauth-migration://offline?data=<base64 protobuf>，一次多个账号
    @Test func googleMigration() throws {
        func varint(_ v: Int) -> [UInt8] { var v = v, out: [UInt8] = []; repeat { var b = UInt8(v & 0x7f); v >>= 7; if v > 0 { b |= 0x80 }; out.append(b) } while v > 0; return out }
        func field(_ n: Int, _ bytes: [UInt8]) -> [UInt8] { varint(n << 3 | 2) + varint(bytes.count) + bytes }
        func num(_ n: Int, _ v: Int) -> [UInt8] { varint(n << 3) + varint(v) }
        func otp(_ secret: String, _ name: String, _ issuer: String, algo: Int, digits: Int, type: Int) -> [UInt8] {
            field(1, Array(secret.utf8)) + field(2, Array(name.utf8)) + field(3, Array(issuer.utf8)) + num(4, algo) + num(5, digits) + num(6, type)
        }
        let payload = field(1, otp("12345678901234567890", "alice@example.com", "Google", algo: 1, digits: 1, type: 2))
            + field(1, otp("abcdefghij", "bob", "AWS", algo: 2, digits: 2, type: 2))
            + field(1, otp("zzzz", "counter", "Old", algo: 1, digits: 1, type: 1))   // HOTP：跳过
            + num(2, 1) + num(3, 1)
        let b64 = Data(payload).base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let list = OTPImport.parse("otpauth-migration://offline?data=\(b64)")
        #expect(list.count == 2)
        #expect(list[0].issuer == "Google" && list[0].name == "alice@example.com" && list[0].secret == Data("12345678901234567890".utf8) && list[0].digits == 6)
        #expect(list[1].issuer == "AWS" && list[1].algorithm == .sha256 && list[1].digits == 8)
    }

    /// 谷歌导出的 name 常带「发行方:」前缀，去掉免得重复显示
    @Test func stripsIssuerPrefixFromName() throws {
        let a = try #require(OTPImport.parse("otpauth://totp/Google:alice?secret=GEZDGNBVGY3TQOJQ&issuer=Google").first)
        #expect(a.name == "alice")
    }
}

@MainActor
struct TwoFactorStoreTests {
    @Test func addListRemoveKeepsSecretOutOfDefaults() throws {
        let suite = "knot-2fa-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let vault = Vault()
        let store = TwoFactorStore(defaults: defaults, secrets: vault.box)
        let acc = OTPAccount(issuer: "GitHub", name: "alice", secret: Data("12345678901234567890".utf8))
        store.add([acc, acc])   // 重复的只加一次
        #expect(store.accounts.count == 1)
        #expect(store.secret(for: store.accounts[0]) == acc.secret)
        let raw = defaults.dictionaryRepresentation().values.compactMap { $0 as? Data }.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!raw.contains("GEZDGNBV") && !raw.contains("12345678901234567890"))   // 密钥不进设置文件
        let again = TwoFactorStore(defaults: defaults, secrets: vault.box)
        #expect(again.accounts.map(\.issuer) == ["GitHub"])
        again.rename(again.accounts[0], issuer: "GH", name: "alice2")
        #expect(again.accounts[0].issuer == "GH")
        again.remove(again.accounts[0])
        #expect(again.accounts.isEmpty && vault.items.isEmpty)
    }

    @Test func search() {
        let store = TwoFactorStore(defaults: UserDefaults(suiteName: "knot-2fa-\(UUID().uuidString)")!, secrets: Vault().box)
        store.add([OTPAccount(issuer: "GitHub", name: "alice", secret: Data("a".utf8)),
                   OTPAccount(issuer: "Google", name: "bob@gmail.com", secret: Data("b".utf8))])
        // 完整关键词列出全部
        for q in ["2fa", "2FA", "otp", "mfa", "totp", "验证码", "两步验证", "动态码", "yzm", "lbyz"] {
            #expect(store.matches(q).count == 2, "\(q)")
        }
        // 关键词 + 空格 + 文字：按发行方 / 账号筛选
        #expect(store.matches("2fa git").map(\.issuer) == ["GitHub"])
        #expect(store.matches("2fa  gmail").map(\.issuer) == ["Google"])
        #expect(store.matches("验证码 git").map(\.issuer) == ["GitHub"])
        #expect(store.matches("2fa weather").isEmpty)
        #expect(store.matches("2fa ").count == 2)
        // 单独输入名字、关键词的一部分：不显示验证码（免得搜 App 时冒出来）
        #expect(store.matches("github").isEmpty)
        #expect(store.matches("git").isEmpty)
        #expect(store.matches("to").isEmpty)
        #expect(store.matches("2f").isEmpty)
    }

}

/// 测试用的假钥匙串
final class Vault: @unchecked Sendable {
    private let lock = NSLock()
    private var store: [String: Data] = [:]
    var items: [String: Data] { lock.withLock { store } }
    var box: TwoFactorStore.SecretVault {
        TwoFactorStore.SecretVault(get: { [self] k in
            if lock.withLock({ denied }) { throw CocoaError(.fileReadNoPermission) }
            return lock.withLock { store[k] }
        }, set: { [self] k, v in
            lock.withLock { if denied { return false }; store[k] = v; return true }
        })
    }
    /// 模拟钥匙串锁着 / 用户点了拒绝
    private var denied = false
    func deny(_ on: Bool) { lock.withLock { denied = on } }
}

@MainActor
struct OTPAvatarTests {
    /// 同一个名字永远是同一个颜色和字母；没名字用 #
    @Test func stableMonogram() {
        #expect(OTPAvatar.letter(for: "github") == "G")
        #expect(OTPAvatar.letter(for: "  ") == "#")
        #expect(OTPAvatar.letter(for: "币安") == "币")
        #expect(OTPAvatar.colorIndex(for: "GitHub") == OTPAvatar.colorIndex(for: "GitHub"))
        #expect(Set(["GitHub", "Google", "Binance", "AWS", "Apple", "Discord"].map { OTPAvatar.colorIndex(for: $0) }).count >= 3)
    }

    /// 倒计时颜色：>10 秒正常，6~10 秒橙，≤5 秒红
    @Test func urgency() {
        #expect(OTPCountdown.level(remaining: 20) == .normal)
        #expect(OTPCountdown.level(remaining: 8) == .soon)
        #expect(OTPCountdown.level(remaining: 5) == .urgent)
    }
}

struct QRReaderTests {
    /// 生成一张含 otpauth 链接的二维码图，能读回来
    @Test func readsGeneratedQR() throws {
        let text = "otpauth://totp/GitHub:alice?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=GitHub"
        let f = CIFilter(name: "CIQRCodeGenerator")!
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        let img = f.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let cg = try #require(CIContext().createCGImage(img.composited(over: CIImage(color: .white).cropped(to: img.extent.insetBy(dx: -40, dy: -40))),
                                                        from: img.extent.insetBy(dx: -40, dy: -40)))
        #expect(QRReader.strings(in: cg) == [text])
        #expect(QRReader.accounts(in: cg).first?.issuer == "GitHub")
    }
}

@MainActor
struct LauncherOTPTests {
    @Test func otpRowsBeforeApps() {
        let vm = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-otp-\(UUID().uuidString)")!))
        let acc = OTPAccount(issuer: "GitHub", name: "alice", secret: Data("12345678901234567890".utf8))
        vm.otpSearch = { q in q == "git" ? [acc] : [] }
        vm.query = "git"
        guard case .otp(let a)? = vm.items.first else { Issue.record("no otp row: \(vm.items)"); return }
        #expect(a.issuer == "GitHub")
        vm.query = "weather"
        #expect(!vm.items.contains { if case .otp = $0 { true } else { false } })
    }

    /// 输入 2fa 列出全部账号，不能截断（17 个就显示 17 个）
    @Test func listsAllAccounts() {
        let vm = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-otp-\(UUID().uuidString)")!))
        let accounts = (0..<17).map { OTPAccount(issuer: "A\($0)", name: "", secret: Data("s\($0)".utf8)) }
        vm.otpSearch = { _ in accounts }
        vm.query = "2fa"
        #expect(vm.items.filter { if case .otp = $0 { true } else { false } }.count == 17)
    }
}

@MainActor
struct LauncherOTPOrderTests {
    private func vm(apps: [AppEntry], accounts: [OTPAccount]) -> LauncherViewModel {
        let vm = LauncherViewModel(apps: apps, usage: UsageStore(defaults: UserDefaults(suiteName: "jt-otp-order-\(UUID().uuidString)")!))
        let store = accounts
        let real = TwoFactorStore(defaults: UserDefaults(suiteName: "jt-otp-order-s-\(UUID().uuidString)")!, secrets: Vault().box)
        real.add(store)
        vm.otpSearch = { real.matches($0) }
        return vm
    }
    private let slackApp = AppEntry(name: "Slack", url: URL(fileURLWithPath: "/Applications/Slack.app"), bundleID: "com.tinyspeck.slackmacgap",
                                    keys: AppEntry.keys(name: "Slack", fileName: "Slack"))
    private let slackOTP = OTPAccount(issuer: "Slack", name: "me", secret: Data("s".utf8))

    /// 单独输入名字：只有应用，不出验证码；2fa + 空格 + 名字：验证码排第一
    @Test func nameQueryShowsNoCodes() {
        let m = vm(apps: [slackApp], accounts: [slackOTP])
        m.query = "slack"
        guard case .app? = m.items.first else { Issue.record("first should be app: \(m.items)"); return }
        #expect(!m.items.contains { if case .otp = $0 { true } else { false } })
        m.query = "2fa slack"
        guard case .otp(let a)? = m.items.first else { Issue.record("first should be otp: \(m.items)"); return }
        #expect(a.issuer == "Slack")
    }

    /// 输入 2fa / 验证码 这类关键词：验证码排第一
    @Test func listAllQueryPutsCodesFirst() {
        let m = vm(apps: [slackApp], accounts: [slackOTP])
        m.query = "2fa"
        guard case .otp? = m.items.first else { Issue.record("first should be otp: \(m.items)"); return }
    }
}

@MainActor
struct LauncherOTPDiscoveryTests {
    private func vm(_ accounts: [OTPAccount]) -> LauncherViewModel {
        let store = TwoFactorStore(defaults: UserDefaults(suiteName: "jt-otp-disc-\(UUID().uuidString)")!, secrets: Vault().box)
        store.add(accounts)
        let app = AppEntry(name: "Slack", url: URL(fileURLWithPath: "/Applications/Slack.app"), bundleID: "x", keys: AppEntry.keys(name: "Slack", fileName: "Slack"))
        let m = LauncherViewModel(apps: [app], usage: UsageStore(defaults: UserDefaults(suiteName: "jt-otp-disc-u-\(UUID().uuidString)")!))
        m.otpSearch = { store.matches($0) }
        m.otpNameSearch = { store.nameMatches($0) }
        return m
    }
    private let slack = OTPAccount(issuer: "Slack", name: "me", secret: Data("s".utf8))

    /// 搜名字时，有同名验证码账号就在应用后面给一行提示；回车把输入框改成「2fa 名字」
    @Test func hintRowForNameMatch() {
        let m = vm([slack])
        m.query = "slack"
        guard case .app? = m.items.first else { Issue.record("app first: \(m.items)"); return }
        let hint = m.items.first { if case .otpHint = $0 { true } else { false } }
        guard case .otpHint(let title, let q)? = hint else { Issue.record("no hint: \(m.items)"); return }
        #expect(title == "Slack" && q == "slack")
        #expect(!m.items.contains { if case .otp = $0 { true } else { false } })
        m.query = "2fa slack"
        #expect(!m.items.contains { if case .otpHint = $0 { true } else { false } })
        m.query = "weather"
        #expect(!m.items.contains { if case .otpHint = $0 { true } else { false } })
    }

    /// 「两步验证码」命令：搜得到；回车把输入框改成「2fa 」；已经在 2fa 模式里就不再显示这条命令
    @Test func twoFactorCommand() {
        let m = vm([slack])
        for q in ["两步", "验证", "lby", "authenticator"] {
            m.query = q
            #expect(m.items.contains { if case .command(let c) = $0 { c.id == "twoFactor" } else { false } }, Comment(rawValue: q + " -> \(m.items)"))
        }
        m.query = "2fa"
        #expect(!m.items.contains { if case .command(let c) = $0 { c.id == "twoFactor" } else { false } })
        m.query = "两步"
        #expect(m.enterTwoFactorMode())
        #expect(m.query == "2fa ")
        // 没有账号：不改输入框（交给调用方去打开设置页）
        let empty = vm([])
        #expect(!empty.enterTwoFactorMode())
    }
}

/// 钥匙串偶尔读不了（锁着、点了拒绝）：账号不能丢
@MainActor
struct TwoFactorKeychainFailureTests {
    let defaults = UserDefaults(suiteName: "knot-2fa-\(UUID().uuidString)")!
    let vault = Vault()
    let github = OTPAccount(issuer: "GitHub", name: "alice", secret: Data("aaaaaaaaaa".utf8))
    let google = OTPAccount(issuer: "Google", name: "bob", secret: Data("bbbbbbbbbb".utf8))

    @Test func unreadableAccountsSurviveLaterSaves() {
        TwoFactorStore(defaults: defaults, secrets: vault.box).add([github])
        vault.deny(true)
        let locked = TwoFactorStore(defaults: defaults, secrets: vault.box)
        #expect(locked.accounts.isEmpty)
        #expect(locked.unreadableCount == 1)
        vault.deny(false)
        locked.add([google])
        #expect(Set(TwoFactorStore(defaults: defaults, secrets: vault.box).accounts.map(\.issuer)) == ["GitHub", "Google"])
    }

    @Test func retryBringsAccountsBack() {
        TwoFactorStore(defaults: defaults, secrets: vault.box).add([github])
        vault.deny(true)
        let store = TwoFactorStore(defaults: defaults, secrets: vault.box)
        vault.deny(false)
        store.retryUnreadable()
        #expect(store.accounts.map(\.issuer) == ["GitHub"] && store.unreadableCount == 0)
    }

    /// 密钥没写进钥匙串就不算加上了，不然重启后这个账号就没了
    @Test func failedWriteIsNotAdded() {
        let store = TwoFactorStore(defaults: defaults, secrets: vault.box)
        vault.deny(true)
        #expect(store.add([github]) == 0)
        #expect(store.accounts.isEmpty && store.lastAddFailed)
    }
}

/// 二维码内容是别人给的：再离谱也不能让 Knot 崩溃
struct HostileOTPTests {
    @Test(arguments: ["10", "-3", "0", "99", "5"]) func badDigitsRejected(_ digits: String) {
        #expect(OTPImport.parse("otpauth://totp/X?secret=GEZDGNBVGY3TQOJQ&digits=\(digits)").isEmpty)
    }

    /// 已经存进设置里的坏数据
    @Test func codeNeverTraps() {
        for d in [-1, 0, 10, 40] { _ = TOTP.code(secret: Data("a".utf8), digits: d) }
        _ = TOTP.code(secret: Data("a".utf8), period: 0)
        #expect(TOTP.remaining(period: 0) >= 0)
    }

    private func parse(_ payload: [UInt8]) -> [OTPAccount] {
        let b64 = Data(payload).base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        return OTPImport.parse("otpauth-migration://offline?data=\(b64)")
    }

    @Test func hugeLengthsAndNumbers() {
        let huge: [UInt8] = [0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01]
        #expect(parse([0x0a] + huge).isEmpty)                                     // 长度超过 Int
        #expect(parse([0x0a, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f, 1]).isEmpty)   // 长度 = Int.max
        let otp: [UInt8] = [0x0a, 1, 0x61, 0x20] + huge + [0x30, 2]                // algorithm = UInt64.max
        #expect(parse([0x0a, UInt8(otp.count)] + otp).isEmpty)
    }

    /// 算法 4 是 MD5：不支持就别加，按 SHA1 算出来的码是错的
    @Test func md5Rejected() {
        let otp: [UInt8] = [0x0a, 1, 0x61, 0x20, 4, 0x30, 2]
        #expect(parse([0x0a, UInt8(otp.count)] + otp).isEmpty)
    }
}
