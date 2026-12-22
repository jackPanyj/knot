import Foundation

/// 两步验证账号列表：名称等放设置里，密钥放钥匙串（每个账号一条 totp.<id>）
@MainActor
final class TwoFactorStore: ObservableObject {
    struct SecretVault: Sendable {
        /// 没有这一条返回 nil；读不了（钥匙串锁着、用户点了拒绝）要抛错，不能当成没有
        var get: @Sendable (String) throws -> Data?
        /// 返回有没有写成功
        var set: @Sendable (String, Data?) -> Bool
        static let keychain = SecretVault(get: { try Keychain.read(account: $0).flatMap { Data(base64Encoded: $0) } },
                                          set: { Keychain.set($1?.base64EncodedString(), account: $0) })
    }

    private struct Meta: Codable { var id, issuer, name: String; var digits, period: Int; var algorithm: TOTP.Algorithm }

    static let shared = TwoFactorStore()

    @Published private(set) var accounts: [OTPAccount] = []
    private let defaults: UserDefaults
    private let secrets: SecretVault
    private static let key = "twoFactorAccounts"

    init(defaults: UserDefaults = .standard, secrets: SecretVault = .keychain) {
        self.defaults = defaults
        self.secrets = secrets
        let metas = (defaults.data(forKey: Self.key)).flatMap { try? JSONDecoder().decode([Meta].self, from: $0) } ?? []
        load(metas)
    }

    /// 从钥匙串取密钥。读不了的先留着名称，保存时一起写回去，不然这个账号就永远丢了
    private func load(_ metas: [Meta]) {
        for m in metas {
            do {
                guard let s = try secrets.get("totp.\(m.id)") else { continue }
                accounts.append(OTPAccount(id: m.id, issuer: m.issuer, name: m.name, secret: s, digits: m.digits, period: m.period, algorithm: m.algorithm))
            } catch {
                unreadable.append(m)
            }
        }
    }

    private var unreadable: [Meta] = []
    /// 钥匙串暂时读不了的账号有几个
    var unreadableCount: Int { unreadable.count }

    /// 再读一次刚才读不了的
    func retryUnreadable() {
        guard !unreadable.isEmpty else { return }
        let metas = unreadable
        unreadable = []
        load(metas)
    }

    /// 上一次 add 有没写进钥匙串的
    private(set) var lastAddFailed = false

    func secret(for a: OTPAccount) -> Data? { accounts.first { $0.id == a.id }?.secret }

    /// 加进来；同一个密钥已经有了就跳过。返回实际新加了几个
    @discardableResult
    func add(_ list: [OTPAccount]) -> Int {
        retryUnreadable()
        var added = 0
        lastAddFailed = false
        for a in list where !accounts.contains(where: { $0.secret == a.secret }) {
            // 密钥没存进钥匙串就不加，不然重启后这个账号就没了
            guard secrets.set("totp.\(a.id)", a.secret) else { lastAddFailed = true; continue }
            accounts.append(a)
            added += 1
        }
        save()
        return added
    }

    func remove(_ a: OTPAccount) {
        _ = secrets.set("totp.\(a.id)", nil)
        accounts.removeAll { $0.id == a.id }
        save()
    }

    func rename(_ a: OTPAccount, issuer: String, name: String) {
        guard let i = accounts.firstIndex(where: { $0.id == a.id }) else { return }
        accounts[i].issuer = issuer.trimmingCharacters(in: .whitespaces)
        accounts[i].name = name.trimmingCharacters(in: .whitespaces)
        save()
    }

    /// 输入这些词进入验证码模式：单独输入列出全部，后面加空格再输入文字按名字筛选（2fa github）
    nonisolated static let listAllKeywords = ["2fa", "otp", "totp", "mfa", "验证码", "两步验证", "动态码", "yzm", "lbyz"]

    /// 拆开查询：是验证码模式就返回筛选文字（可能为空），否则 nil
    nonisolated static func filter(in query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespaces)
        let head = q.prefix { !$0.isWhitespace }
        guard listAllKeywords.contains(head.lowercased()) else { return nil }
        return q.dropFirst(head.count).trimmingCharacters(in: .whitespaces)
    }

    nonisolated static func isListAllQuery(_ query: String) -> Bool { filter(in: query) != nil }

    /// 启动器里只有验证码模式才出结果：单独输入名字不显示（免得搜 App 时冒出来）
    func matches(_ query: String) -> [OTPAccount] {
        guard let f = Self.filter(in: query)?.lowercased() else { return [] }
        if f.isEmpty { return accounts }
        return accounts.filter { $0.issuer.lowercased().contains(f) || $0.name.lowercased().contains(f) }
    }

    /// 按名字找账号（用来在搜 App 时提示「这个有两步验证码」），至少 2 个字符
    func nameMatches(_ query: String) -> [OTPAccount] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2 else { return [] }
        return accounts.filter { $0.issuer.lowercased().contains(q) || $0.name.lowercased().contains(q) }
    }

    private func save() {
        let metas = accounts.map { Meta(id: $0.id, issuer: $0.issuer, name: $0.name, digits: $0.digits, period: $0.period, algorithm: $0.algorithm) } + unreadable
        defaults.set(try? JSONEncoder().encode(metas), forKey: Self.key)
    }
}
