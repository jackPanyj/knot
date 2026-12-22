import Foundation

/// 逐行读很大的记录文件，从头到尾只用一块缓冲区。
/// 不要给每行建 String / Data：行长各不相同，释放后系统分配器会按大小各留一块备用，
/// 读几 GB 的记录能让内存多占一百多 MB 不还（malloc_zone_pressure_relief 也收不回来）
final class LogReader {
    private(set) var capacity: Int
    private var buffer: UnsafeMutableRawPointer

    init(capacity: Int = 1 << 20) {
        self.capacity = capacity
        buffer = .allocate(byteCount: capacity, alignment: 16)
    }

    deinit { buffer.deallocate() }

    /// 从文件当前位置读到末尾，把含有任一关键字的行交给 body（只在调用期间有效）；返回读完了多少字节的整行
    func forEachLine(of file: FileHandle, containing keys: [String], _ body: (UnsafeRawBufferPointer) -> Void) -> UInt64 {
        var consumed: UInt64 = 0, filled = 0
        while true {
            if filled == capacity { grow() }   // 一行比缓冲区还长
            let n = read(file.fileDescriptor, buffer + filled, capacity - filled)
            guard n > 0 else { return consumed }
            let fresh = UnsafeRawBufferPointer(start: buffer + filled, count: n)
            guard let nl = fresh.lastIndex(of: 0x0A) else { filled += n; continue }
            let complete = filled + nl + 1
            filled += n
            // 解析 JSON 会产生自动释放的临时对象，每块清一次
            autoreleasepool { Self.split(UnsafeRawBufferPointer(start: buffer, count: complete), containing: keys, body) }
            consumed += UInt64(complete)
            filled -= complete
            memmove(buffer, buffer + complete, filled)
        }
    }

    private func grow() {
        let bigger = UnsafeMutableRawPointer.allocate(byteCount: capacity * 2, alignment: 16)
        bigger.copyMemory(from: buffer, byteCount: capacity)
        buffer.deallocate()
        buffer = bigger
        capacity *= 2
    }

    private static func split(_ raw: UnsafeRawBufferPointer, containing keys: [String], _ body: (UnsafeRawBufferPointer) -> Void) {
        var start = 0
        while start < raw.count {
            let rest = UnsafeRawBufferPointer(rebasing: raw[start...])
            let len = rest.offset(of: "\n") ?? rest.count
            let line = UnsafeRawBufferPointer(rebasing: rest[..<len])
            if keys.contains(where: { line.offset(of: $0) != nil }) { body(line) }
            start += len + 1
        }
    }
}

/// 直接在一行 JSON 的字节上取几个字段，只拷贝取到的那一小段
extension UnsafeRawBufferPointer {
    func offset(of key: String) -> Int? {
        var k = key
        return k.withUTF8 { n in
            guard let base = baseAddress, count >= n.count, let hit = memmem(base, count, n.baseAddress!, n.count) else { return nil }
            return UnsafeRawPointer(hit) - base
        }
    }

    /// "key":"value" 里的 value（找第一个）
    func field(_ prefix: String) -> String? {
        guard let at = offset(of: prefix) else { return nil }
        let rest = self[(at + prefix.utf8.count)...]
        guard let end = rest.firstIndex(of: UInt8(ascii: "\"")) else { return nil }
        return String(decoding: rest[..<end], as: UTF8.self)
    }

    /// "key":{...} 里的那个对象（按括号配对；usage 里没有带括号的字符串）
    func object(_ prefix: String) -> Data? {
        guard let at = offset(of: prefix) else { return nil }
        let rest = self[(at + prefix.utf8.count)...]
        guard rest.first == UInt8(ascii: "{") else { return nil }
        var depth = 0
        for i in rest.indices {
            if rest[i] == UInt8(ascii: "{") { depth += 1 } else if rest[i] == UInt8(ascii: "}") {
                depth -= 1
                if depth == 0 { return Data(rest[...i]) }
            }
        }
        return nil
    }
}
