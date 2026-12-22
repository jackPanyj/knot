import Testing
import Foundation
@testable import Knot

/// 读记录文件用一块固定的缓冲区：行被切在两块之间、一行比缓冲区还长、最后一行没写完，都不能算错
struct LogReaderTests {
    private func read(_ text: String, capacity: Int, from: UInt64 = 0) throws -> (lines: [String], offset: UInt64, capacity: Int) {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("knot-lines-\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: u) }
        try Data(text.utf8).write(to: u)
        let r = LogReader(capacity: capacity)
        var out: [String] = []
        let h = try FileHandle(forReadingFrom: u)
        defer { try? h.close() }
        try h.seek(toOffset: from)
        let n = r.forEachLine(of: h, containing: ["hit"]) { out.append(String(decoding: $0, as: UTF8.self)) }
        return (out, n, r.capacity)
    }

    @Test func linesAcrossChunks() throws {
        let r = try read("hit 1\nskip\nhit 22\nhit 333\n", capacity: 8)
        #expect(r.lines == ["hit 1", "hit 22", "hit 333"])
        #expect(r.offset == 26 && r.capacity == 8)
    }

    @Test func lineLongerThanBuffer() throws {
        let long = "hit " + String(repeating: "x", count: 100)
        let r = try read("a\n\(long)\nhit b\n", capacity: 16)
        #expect(r.lines == [long, "hit b"])
        #expect(r.capacity == 128)
    }

    /// 正在写的半行留到下次再读，不计入读到的位置
    @Test func unfinishedLastLine() throws {
        let r = try read("hit 1\nhit unfin", capacity: 64)
        #expect(r.lines == ["hit 1"] && r.offset == 6)
    }

    @Test func fieldsAndObjects() throws {
        let line = #"{"id":"msg_1","n":{"a":{"b":1},"c":2},"end":"unterminated"#
        try Array(line.utf8).withUnsafeBytes { raw in
            #expect(raw.field("\"id\":\"msg_") == "1")
            #expect(raw.field("\"end\":\"") == nil)
            #expect(raw.field("\"none\":\"") == nil)
            let n = try #require(raw.object("\"n\":"))
            #expect(String(decoding: n, as: UTF8.self) == #"{"a":{"b":1},"c":2}"#)
            #expect(raw.object("\"id\":") == nil)
        }
    }
}
