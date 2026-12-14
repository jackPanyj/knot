import Testing
import AppKit
@testable import Knot

struct TextRecognizerTests {
    @Test func recognizesRenderedText() async throws {
        let w = 800, h = 200
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSAttributedString(string: "Hello 世界", attributes: [.font: NSFont.systemFont(ofSize: 72), .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 40, y: 60))
        NSGraphicsContext.restoreGraphicsState()
        let text = try await TextRecognizer.recognize(ctx.makeImage()!)
        #expect(text.contains("Hello"))
        #expect(text.contains("世界"))
    }

    @Test func blankImageGivesEmptyText() async throws {
        let ctx = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(try await TextRecognizer.recognize(ctx.makeImage()!).isEmpty)
    }
}
