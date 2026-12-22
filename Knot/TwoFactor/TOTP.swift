import Foundation
import CryptoKit

/// Base32（RFC 4648），两步验证的密钥都是这种格式；容忍小写、空格、短横线和末尾的 =
enum Base32 {
    static func decode(_ s: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup: [Character: UInt8] = [:]
        for (i, c) in alphabet.enumerated() { lookup[c] = UInt8(i) }
        let clean = s.uppercased().filter { !" -=\n\t".contains($0) }
        guard !clean.isEmpty else { return nil }
        var out = Data(), buffer: UInt32 = 0, bits = 0
        for c in clean {
            guard let v = lookup[c] else { return nil }
            buffer = (buffer << 5) | UInt32(v)
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((buffer >> UInt32(bits)) & 0xff))
            }
        }
        return out.isEmpty ? nil : out
    }
}

/// 基于时间的一次性密码（RFC 6238），谷歌验证器那种 6 位码
enum TOTP {
    enum Algorithm: String, Codable, Sendable { case sha1, sha256, sha512 }

    static func code(secret: Data, at date: Date = Date(), digits: Int = 6, period: Int = 30, algorithm: Algorithm = .sha1) -> String {
        let digits = min(max(digits, 1), 9), period = max(period, 1)   // 存下来的坏数据也不能崩
        let counter = UInt64(max(0, date.timeIntervalSince1970) / Double(period))
        var big = counter.bigEndian
        let message = Data(bytes: &big, count: 8)
        let key = SymmetricKey(data: secret)
        let mac: [UInt8] = switch algorithm {
        case .sha1: Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let value = (UInt32(mac[offset] & 0x7f) << 24) | (UInt32(mac[offset + 1]) << 16) | (UInt32(mac[offset + 2]) << 8) | UInt32(mac[offset + 3])
        var mod: UInt32 = 1
        for _ in 0..<digits { mod *= 10 }
        let s = String(value % mod)
        return String(repeating: "0", count: max(0, digits - s.count)) + s
    }

    /// 当前这个码还剩几秒
    static func remaining(at date: Date = Date(), period: Int = 30) -> Int {
        let period = max(period, 1)
        return period - Int(date.timeIntervalSince1970) % period
    }

    /// 显示用：6 位分成「123 456」
    static func grouped(_ code: String) -> String {
        guard code.count >= 6 else { return code }
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return code[..<mid] + " " + code[mid...]
    }
}

/// 一个两步验证账号。密钥只在内存和钥匙串里，不写进设置文件
struct OTPAccount: Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var issuer: String
    var name: String
    var secret: Data
    var digits = 6
    var period = 30
    var algorithm: TOTP.Algorithm = .sha1

    var title: String { issuer.isEmpty ? (name.isEmpty ? String(localized: "未命名") : name) : issuer }
    var subtitle: String { issuer.isEmpty ? "" : name }
    func code(at date: Date = Date()) -> String { TOTP.code(secret: secret, at: date, digits: digits, period: period, algorithm: algorithm) }
}

/// 把用户给的东西解析成账号：otpauth:// 链接、谷歌验证器导出的 otpauth-migration:// 链接、或者直接一串 Base32 密钥
enum OTPImport {
    static func parse(_ text: String) -> [OTPAccount] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("otpauth-migration://") { return migration(t) }
        if t.lowercased().hasPrefix("otpauth://") { return otpauth(t).map { [$0] } ?? [] }
        // 只有密钥：至少 16 个 Base32 字符（谷歌给的是 16 或 32 个），免得把普通单词当成密钥
        let compact = t.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 16, compact.allSatisfy({ $0.isLetter || "234567=".contains($0) }),
              let secret = Base32.decode(t), secret.count >= 5 else { return [] }
        return [OTPAccount(issuer: "", name: "", secret: secret)]
    }

    private static func otpauth(_ s: String) -> OTPAccount? {
        guard let c = URLComponents(string: s), c.host?.lowercased() == "totp" else { return nil }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard let secret = q["secret"].flatMap(Base32.decode) else { return nil }
        var label = String(c.path.dropFirst())
        var issuer = q["issuer"] ?? ""
        if let colon = label.firstIndex(of: ":") {
            let prefix = String(label[..<colon])
            if issuer.isEmpty { issuer = prefix }
            if prefix == issuer { label = String(label[label.index(after: colon)...]).trimmingCharacters(in: .whitespaces) }
        }
        let algo: TOTP.Algorithm = switch (q["algorithm"] ?? "").uppercased() {
        case "SHA256": .sha256
        case "SHA512": .sha512
        default: .sha1
        }
        let digits = Int(q["digits"] ?? "") ?? 6
        guard (6...8).contains(digits) else { return nil }
        return OTPAccount(issuer: issuer, name: label, secret: secret, digits: digits,
                          period: max(1, Int(q["period"] ?? "") ?? 30), algorithm: algo)
    }

    /// 谷歌验证器导出：data 是 base64 的 protobuf（MigrationPayload），字段 1 是一个个账号
    private static func migration(_ s: String) -> [OTPAccount] {
        guard let c = URLComponents(string: s), let raw = c.queryItems?.first(where: { $0.name == "data" })?.value else { return [] }
        var b64 = raw.replacingOccurrences(of: " ", with: "+")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return [] }
        return Proto.fields(Array(data)).compactMap { f -> OTPAccount? in
            guard f.number == 1, case .bytes(let otp) = f.value else { return nil }
            var secret = Data(), name = "", issuer = "", algo: UInt64 = 1, digits: UInt64 = 1, type: UInt64 = 2
            for g in Proto.fields(otp) {
                switch (g.number, g.value) {
                case (1, .bytes(let b)): secret = Data(b)
                case (2, .bytes(let b)): name = String(decoding: b, as: UTF8.self)
                case (3, .bytes(let b)): issuer = String(decoding: b, as: UTF8.self)
                case (4, .varint(let v)): algo = v
                case (5, .varint(let v)): digits = v
                case (6, .varint(let v)): type = v
                default: break
                }
            }
            guard type == 2, !secret.isEmpty, algo <= 3 else { return nil }   // 只要基于时间的；4 是 MD5，不支持
            if let colon = name.firstIndex(of: ":"), String(name[..<colon]) == issuer {
                name = String(name[name.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
            return OTPAccount(issuer: issuer, name: name, secret: secret, digits: digits == 2 ? 8 : 6,
                              algorithm: algo == 2 ? .sha256 : algo == 3 ? .sha512 : .sha1)
        }
    }
}

/// 最小的 protobuf 读取：只认 varint 和长度前缀两种
private enum Proto {
    enum Value { case varint(UInt64), bytes([UInt8]) }
    struct Field { let number: Int; let value: Value }

    static func fields(_ b: [UInt8]) -> [Field] {
        var out: [Field] = [], i = 0
        func varint() -> UInt64? {
            var v: UInt64 = 0, shift: UInt64 = 0
            while i < b.count, shift < 64 {
                let byte = b[i]; i += 1
                v |= UInt64(byte & 0x7f) << shift
                if byte & 0x80 == 0 { return v }
                shift += 7
            }
            return nil
        }
        while i < b.count {
            guard let key = varint() else { break }
            let number = Int(key >> 3)
            switch key & 7 {
            case 0: guard let v = varint() else { return out }; out.append(Field(number: number, value: .varint(v)))
            case 2:
                guard let len = varint(), len <= UInt64(b.count - i) else { return out }
                out.append(Field(number: number, value: .bytes(Array(b[i..<i + Int(len)])))); i += Int(len)
            case 1: i = min(i + 8, b.count)
            case 5: i = min(i + 4, b.count)
            default: return out
            }
        }
        return out
    }
}
