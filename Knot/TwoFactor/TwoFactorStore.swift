import Foundation

/// 两步验证账号列表：名称等放设置里，密钥放钥匙串（每个账号一条 totp.<id>）
@MainActor
final class TwoFactorStore: ObservableObject {
    struct SecretVault: Sendable {
        var get: @Sendable (String) -> Data?
        var set: @Sendable (String, Data?) -> Void
        static let keychain = SecretVault(get: { Keychain.get(account: $0).flatMap { Data(base64Encoded: $0) } },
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
        accounts = metas.compactMap { m in
            guard let s = secrets.get("totp.\(m.id)") else { return nil }
            return OTPAccount(id: m.id, issuer: m.issuer, name: m.name, secret: s, digits: m.digits, period: m.period, algorithm: m.algorithm)
        }
    }

    func secret(for a: OTPAccount) -> Data? { accounts.first { $0.id == a.id }?.secret }

    /// 加进来；同一个密钥已经有了就跳过。返回实际新加了几个
    @discardableResult
    func add(_ list: [OTPAccount]) -> Int {
        var added = 0
        for a in list where !accounts.contains(where: { $0.secret == a.secret }) {
            secrets.set("totp.\(a.id)", a.secret)
            accounts.append(a)
            added += 1
        }
        save()
        return added
    }

    func remove(_ a: OTPAccount) {
        secrets.set("totp.\(a.id)", nil)
        accounts.removeAll { $0.id == a.id }
        save()
    }

    func rename(_ a: OTPAccount, issuer: String, name: String) {
        guard let i = accounts.firstIndex(where: { $0.id == a.id }) else { return }
        accounts[i].issuer = issuer.trimmingCharacters(in: .whitespaces)
        accounts[i].name = name.trimmingCharacters(in: .whitespaces)
        save()
    }

    /// 输入这些词（或者它们的前两个字以上）列出全部账号
    nonisolated static let listAllKeywords = ["2fa", "otp", "totp", "mfa", "验证码", "两步验证", "动态码", "yzm", "lbyz", "dtm"]

    /// 是不是「列出全部验证码」的关键词（至少 2 个字符的前缀）
    nonisolated static func isListAllQuery(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.count >= 2 && listAllKeywords.contains { $0.hasPrefix(q) }
    }

    /// 启动器里怎么搜到：关键词列出全部；否则按发行方、账号名匹配（至少 2 个字符）
    func matches(_ query: String) -> [OTPAccount] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2 else { return [] }
        if Self.isListAllQuery(q) { return accounts }
        return accounts.filter { $0.issuer.lowercased().contains(q) || $0.name.lowercased().contains(q) }
    }

    private func save() {
        let metas = accounts.map { Meta(id: $0.id, issuer: $0.issuer, name: $0.name, digits: $0.digits, period: $0.period, algorithm: $0.algorithm) }
        defaults.set(try? JSONEncoder().encode(metas), forKey: Self.key)
    }
}
