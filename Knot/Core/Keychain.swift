import Foundation
import Security

/// API key 只存在系统钥匙串里
enum Keychain {
    static let service = "com.jack.knot"

    struct ReadError: Error { let status: OSStatus }

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// 存（空的就删掉）；返回有没有成功。已有的原地改，不先删再加：加失败的话旧的也没了
    @discardableResult
    static func set(_ value: String?, account: String) -> Bool {
        let query = query(account)
        guard let value, !value.isEmpty else {
            let s = SecItemDelete(query as CFDictionary)
            return s == errSecSuccess || s == errSecItemNotFound
        }
        let data = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(data) { $1 } as CFDictionary, nil) }
        if status != errSecSuccess { knotLog("keychain write failed: \(status)", level: "error") }
        return status == errSecSuccess
    }

    /// 没有这一条返回 nil；读不了（锁着、用户点了拒绝）抛错——不能当成没有
    static func read(account: String) throws -> String? {
        let query = query(account).merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else {
            knotLog("keychain read failed: \(status)", level: "error")
            throw ReadError(status: status)
        }
        return String(data: data, encoding: .utf8)
    }

    static func get(account: String) -> String? { (try? read(account: account)) ?? nil }
}

/// 设置里填 key 的输入框：记住钥匙串里现在是什么，只有用户真的改了才写回去
struct SecretField {
    private var saved = ""
    /// 钥匙串读不了（和「没填过」不一样）
    private(set) var unreadable = false

    /// 读出来显示；读不了显示空的
    mutating func load(_ read: () throws -> String?) -> String {
        do { saved = try read() ?? ""; unreadable = false } catch { saved = ""; unreadable = true }
        return saved
    }

    /// 输入框变成 v 了：要不要写回钥匙串
    mutating func shouldSave(_ v: String) -> Bool {
        guard v != saved else { return false }
        saved = v
        return true
    }
}
