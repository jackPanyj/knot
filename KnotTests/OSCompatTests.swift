import Testing
import Foundation
import AppKit
@testable import Knot

struct OSCompatTests {
    /// 系统翻译要 macOS 26：老系统上不显示这个服务，免得每次都多一张报错卡片
    @Test func appleTranslationFilteredOnOldSystems() {
        let all = TranslationServiceConfig.defaults
        #expect(TranslationServiceConfig.usable(all, appleAvailable: false).map(\.kind) == [.google, .ai])
        #expect(TranslationServiceConfig.usable(all, appleAvailable: true).map(\.kind) == [.apple, .google, .ai])
    }
}

struct LegacyOCRTests {
    /// macOS 14 走的老文字识别接口也能认出字
    @Test func legacyRecognizesText() throws {
        let size = CGSize(width: 600, height: 120)
        let img = NSImage(size: size, flipped: false) { r in
            NSColor.white.setFill(); r.fill()
            ("Knot 两步验证" as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
            return true
        }
        let cg = try #require(img.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let text = try TextRecognizer.legacy(cg)
        #expect(text.contains("Knot"))
        #expect(text.contains("验证"))
    }
}
