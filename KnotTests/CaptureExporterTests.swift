import Testing
import Foundation
import CoreGraphics
import ImageIO
@testable import Knot

struct CaptureExporterTests {
    private func image(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0, green: 0.5, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jt-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private let date: Date = {
        var c = DateComponents(year: 2026, month: 12, day: 13, hour: 23, minute: 5, second: 9)
        c.timeZone = .current
        return Calendar(identifier: .gregorian).date(from: c)!
    }()

    @Test func fileNameFormat() {
        #expect(CaptureExporter.fileName(at: date) == "截图 2026-12-13 23.05.09.png")
    }

    @Test func saveAvoidsOverwrite() throws {
        let dir = try tempDir()
        let a = try CaptureExporter.save(image(10, 10), to: dir, at: date)
        let b = try CaptureExporter.save(image(10, 10), to: dir, at: date)
        #expect(a.lastPathComponent == "截图 2026-12-13 23.05.09.png")
        #expect(b.lastPathComponent == "截图 2026-12-13 23.05.09 2.png")
    }

    @Test func savedPNGHasOriginalPixelSize() throws {
        let dir = try tempDir()
        let url = try CaptureExporter.save(image(300, 120), to: dir, at: date)
        let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let saved = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        #expect(saved.width == 300 && saved.height == 120)
    }

    @Test func saveCreatesMissingDirectory() throws {
        let dir = try tempDir().appendingPathComponent("sub")
        let url = try CaptureExporter.save(image(5, 5), to: dir, at: date)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}
