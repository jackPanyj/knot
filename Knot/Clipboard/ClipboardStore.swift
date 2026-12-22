import Foundation
import SQLite3
import CryptoKit

enum ClipboardStoreError: Error { case sqlite(String) }

/// 剪贴板历史的存储：SQLite 存记录，图片 / RTF 存成文件
final class ClipboardStore {
    static let maxTextBytes = 1_048_576

    private var db: OpaquePointer?
    private let payloadDir: URL

    init(directory: URL) throws {
        payloadDir = directory.appendingPathComponent("payloads")
        try FileManager.default.createDirectory(at: payloadDir, withIntermediateDirectories: true)
        guard sqlite3_open(directory.appendingPathComponent("clipboard.sqlite").path, &db) == SQLITE_OK else {
            throw ClipboardStoreError.sqlite("open failed")
        }
        try exec("""
        CREATE TABLE IF NOT EXISTS items (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          kind TEXT NOT NULL, text TEXT NOT NULL, payloadPath TEXT, fileURLs TEXT,
          sourceBundleID TEXT, contentHash TEXT NOT NULL UNIQUE,
          createdAt REAL NOT NULL, lastUsedAt REAL NOT NULL, pinned INTEGER NOT NULL DEFAULT 0);
        CREATE INDEX IF NOT EXISTS idx_order ON items(pinned, lastUsedAt);
        """)
        // 查询里直接用 isLink 判断，过滤结果和列表图标才一致
        sqlite3_create_function_v2(db, "is_link", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { ctx, _, argv in
            var hit = false
            if let v = argv?[0], sqlite3_value_bytes(v) <= ClipboardCategory.maxLinkBytes, let c = sqlite3_value_text(v) {
                hit = ClipboardCategory.isLink(String(cString: c))
            }
            sqlite3_result_int(ctx, hit ? 1 : 0)
        }, nil, nil, nil)
    }

    deinit { sqlite3_close(db) }

    /// 记一条。内容和已有记录相同时，只把那条移到最前面
    @discardableResult
    func add(_ s: PasteboardSnapshot, now: Date = Date()) throws -> ClipboardItem? {
        let kind: ClipboardItem.Kind
        var text = ""
        var hashInput = Data()
        if !s.fileURLs.isEmpty {
            kind = .files
            text = s.fileURLs.map(\.path).joined(separator: "\n")
            hashInput = Data(text.utf8)
        } else if let str = s.string, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            kind = s.rtf == nil ? .text : .richText
            text = Self.truncate(str)
            hashInput = Data(str.utf8)
        } else if let png = s.png, !png.isEmpty {
            kind = .image
            hashInput = png
        } else {
            return nil
        }
        let hash = Self.hash(kind, hashInput)

        if let existing = try fetch("WHERE contentHash = ?", [hash], limit: 1).first {
            try run("UPDATE items SET lastUsedAt = ? WHERE id = ?", [now.timeIntervalSince1970, existing.id])
            // 字一样、格式变了：换成这次复制的格式
            if kind == .richText, let rtf = s.rtf, let path = existing.payloadPath { try rtf.write(to: URL(fileURLWithPath: path), options: .atomic) }
            var updated = existing
            updated.lastUsedAt = now
            return updated
        }

        var payloadPath: String?
        if kind == .image, let png = s.png {
            payloadPath = payloadDir.appendingPathComponent("\(hash).png").path
            try png.write(to: URL(fileURLWithPath: payloadPath!))
        } else if kind == .richText, let rtf = s.rtf {
            payloadPath = payloadDir.appendingPathComponent("\(hash).rtf").path
            try rtf.write(to: URL(fileURLWithPath: payloadPath!))
        }
        let filesJSON = s.fileURLs.isEmpty ? nil : String(data: try JSONEncoder().encode(s.fileURLs.map(\.path)), encoding: .utf8)
        try run("""
        INSERT INTO items (kind, text, payloadPath, fileURLs, sourceBundleID, contentHash, createdAt, lastUsedAt, pinned)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
        """, [kind.rawValue, text, payloadPath, filesJSON, s.sourceBundleID, hash, now.timeIntervalSince1970, now.timeIntervalSince1970])
        return ClipboardItem(id: sqlite3_last_insert_rowid(db), kind: kind, text: text, payloadPath: payloadPath,
                             fileURLs: s.fileURLs, sourceBundleID: s.sourceBundleID, contentHash: hash,
                             createdAt: now, lastUsedAt: now, pinned: false)
    }

    /// 钉住的在前，其余按最近使用排序；query 为空时不按文字筛。先按类型过滤再取前 limit 条
    func items(matching query: String, category: ClipboardCategory = .all, limit: Int) throws -> [ClipboardItem] {
        var conditions: [String] = []
        var args: [Any?] = []
        switch category {
        case .all: break
        case .text: conditions.append("kind IN ('text', 'richText') AND NOT is_link(text)")
        case .link: conditions.append("kind IN ('text', 'richText') AND is_link(text)")
        case .image: conditions.append("kind = 'image'")
        case .files: conditions.append("kind = 'files'")
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let escaped = q.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
            conditions.append("text LIKE ? ESCAPE '\\' COLLATE NOCASE")
            args.append("%\(escaped)%")
        }
        return try fetch(conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND "), args, limit: limit)
    }

    /// 改一条文字的内容，改完排到最前面。带格式的改过后是纯文字；改成和另一条一样就合成一条；
    /// 改的时候那条已经被清掉了，就存成新的一条。空内容、图片、文件不改，返回 nil
    @discardableResult
    func updateText(_ id: Int64, to text: String, now: Date = Date()) throws -> ClipboardItem? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let item = try fetch("WHERE id = ?", [id], limit: 1).first else {
            return try add(PasteboardSnapshot(types: [], string: text, rtf: nil, png: nil, fileURLs: [], sourceBundleID: nil), now: now)
        }
        guard item.isEditable else { return nil }
        if text.utf8.elementsEqual(item.text.utf8) { return item }
        let hash = Self.hash(.text, Data(text.utf8)), time = now.timeIntervalSince1970
        if let same = try fetch("WHERE contentHash = ? AND id != ?", [hash, id], limit: 1).first {
            try run("UPDATE items SET lastUsedAt = ?, pinned = ? WHERE id = ?", [time, item.pinned || same.pinned ? 1 : 0, same.id])
            try delete(id)
            return try fetch("WHERE id = ?", [same.id], limit: 1).first
        }
        try run("UPDATE items SET kind = 'text', text = ?, payloadPath = NULL, contentHash = ?, lastUsedAt = ? WHERE id = ?",
                [Self.truncate(text), hash, time, id])
        removePayload(item)
        return try fetch("WHERE id = ?", [id], limit: 1).first
    }

    func touch(_ id: Int64, now: Date = Date()) throws {
        try run("UPDATE items SET lastUsedAt = ? WHERE id = ?", [now.timeIntervalSince1970, id])
    }

    func setPinned(_ id: Int64, _ pinned: Bool) throws {
        try run("UPDATE items SET pinned = ? WHERE id = ?", [pinned ? 1 : 0, id])
    }

    func delete(_ id: Int64) throws {
        for item in try fetch("WHERE id = ?", [id], limit: 1) { removePayload(item) }
        try run("DELETE FROM items WHERE id = ?", [id])
    }

    func clearAll() throws {
        for item in try fetch("", [], limit: Int.max) { removePayload(item) }
        try run("DELETE FROM items", [])
    }

    /// 清掉超过保留天数、或超出条数上限的记录（钉住的不动）
    func prune(maxItems: Int, maxAge: TimeInterval, now: Date = Date()) throws {
        let cutoff = now.timeIntervalSince1970 - maxAge
        var doomed = try fetch("WHERE pinned = 0 AND lastUsedAt < ?", [cutoff], limit: Int.max)
        let rest = try fetch("WHERE pinned = 0 AND lastUsedAt >= ?", [cutoff], limit: Int.max)
        if rest.count > maxItems { doomed += rest[maxItems...] }
        for item in doomed {
            removePayload(item)
            try run("DELETE FROM items WHERE id = ?", [item.id])
        }
    }

    // MARK: - 内部

    private static func hash(_ kind: ClipboardItem.Kind, _ data: Data) -> String {
        kind.rawValue + "-" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func truncate(_ s: String) -> String {
        guard s.utf8.count > maxTextBytes else { return s }
        var end = s.utf8.index(s.utf8.startIndex, offsetBy: maxTextBytes)
        while !s.indices.contains(end) && end > s.startIndex { end = s.utf8.index(before: end) }
        return String(s[..<end])
    }

    private func removePayload(_ item: ClipboardItem) {
        if let path = item.payloadPath { try? FileManager.default.removeItem(atPath: path) }
    }

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "exec failed"
            sqlite3_free(err)
            throw ClipboardStoreError.sqlite(msg)
        }
    }

    private func prepare(_ sql: String, _ args: [Any?]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw ClipboardStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            let idx = Int32(i + 1)
            switch arg {
            case let v as String: sqlite3_bind_text(stmt, idx, v, -1, transient)
            case let v as Double: sqlite3_bind_double(stmt, idx, v)
            case let v as Int: sqlite3_bind_int64(stmt, idx, Int64(v))
            case let v as Int64: sqlite3_bind_int64(stmt, idx, v)
            default: sqlite3_bind_null(stmt, idx)
            }
        }
        return stmt
    }

    private func run(_ sql: String, _ args: [Any?]) throws {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw ClipboardStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func fetch(_ whereClause: String, _ args: [Any?], limit: Int) throws -> [ClipboardItem] {
        let sql = "SELECT id, kind, text, payloadPath, fileURLs, sourceBundleID, contentHash, createdAt, lastUsedAt, pinned FROM items \(whereClause) ORDER BY pinned DESC, lastUsedAt DESC LIMIT ?"
        let stmt = try prepare(sql, args + [limit == Int.max ? -1 : limit])
        defer { sqlite3_finalize(stmt) }
        var out: [ClipboardItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            func str(_ i: Int32) -> String? { sqlite3_column_text(stmt, i).map { String(cString: $0) } }
            let files = str(4).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
            out.append(ClipboardItem(
                id: sqlite3_column_int64(stmt, 0),
                kind: ClipboardItem.Kind(rawValue: str(1) ?? "") ?? .text,
                text: str(2) ?? "", payloadPath: str(3),
                fileURLs: files.map { URL(fileURLWithPath: $0) },
                sourceBundleID: str(5), contentHash: str(6) ?? "",
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                lastUsedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8)),
                pinned: sqlite3_column_int(stmt, 9) != 0))
        }
        return out
    }
}
