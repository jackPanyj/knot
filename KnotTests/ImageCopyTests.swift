import Testing
import AppKit
@testable import Knot

/// 复制图片只放 PNG：未压缩的 TIFF 会留在 Knot 的内存里（一张 4K 截图 32 MB，还会累加），
/// 别的 App 要 TIFF 时系统会自己从 PNG 转
@MainActor
struct ImageCopyTests {
    private func image(_ w: Int, _ h: Int) throws -> CGImage {
        let c = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return try #require(c.makeImage())
    }

    /// 只放了 PNG，但要 TIFF 的 App 照样拿得到，像素和点尺寸都对
    private func check(_ pb: NSPasteboard, pixels: (Int, Int), points: NSSize) throws {
        let item = try #require(pb.pasteboardItems?.first)
        #expect(item.types.contains(.png))
        #expect(!item.types.contains(.tiff))
        let tiff = try #require(pb.data(forType: .tiff).flatMap(NSBitmapImageRep.init(data:)))
        #expect(tiff.pixelsWide == pixels.0 && tiff.pixelsHigh == pixels.1)
        #expect(NSImage(pasteboard: pb)?.size == points)
    }

    @Test func screenshotCopyKeepsOnlyPNG() throws {
        let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }
        CaptureExporter.copy(try image(200, 100), scale: 2, to: pb)
        try check(pb, pixels: (200, 100), points: NSSize(width: 100, height: 50))
    }

    @Test func pastingFromHistoryKeepsOnlyPNG() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("imgcopy-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ClipboardStore(directory: dir)
        let png = try CaptureExporter.png(try image(200, 100), scale: 2)
        let item = try #require(try store.add(PasteboardSnapshot(types: ["public.png"], string: nil, rtf: nil, png: png, fileURLs: [], sourceBundleID: nil)))
        let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }
        Paster.write(item, store: store, to: pb)
        try check(pb, pixels: (200, 100), points: NSSize(width: 100, height: 50))
        #expect(pb.types?.contains(Paster.marker) == true)
    }
}
