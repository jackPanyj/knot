import Testing
import AppKit
@testable import Knot

struct ColorFormatTests {
    private let red = RGBA(hex: 0xFF3B30)

    @Test func formats() {
        #expect(ColorFormat.hex.string(red) == "#FF3B30")
        #expect(ColorFormat.rgb.string(red) == "rgb(255, 59, 48)")
        #expect(ColorFormat.hsl.string(red) == "hsl(3, 100%, 59%)")
        #expect(ColorFormat.oklch.string(red) == "oklch(0.6542 0.2321 28.66)")
    }

    /// 黑、白、灰没有色相，不能写出 NaN 或一串没意义的数
    @Test func grays() {
        #expect(ColorFormat.hsl.string(RGBA(hex: 0x000000)) == "hsl(0, 0%, 0%)")
        #expect(ColorFormat.hsl.string(RGBA(hex: 0xFFFFFF)) == "hsl(0, 0%, 100%)")
        #expect(ColorFormat.oklch.string(RGBA(hex: 0x000000)) == "oklch(0 0 0)")
        #expect(ColorFormat.oklch.string(RGBA(hex: 0xFFFFFF)) == "oklch(1 0 0)")
        #expect(ColorFormat.oklch.string(RGBA(hex: 0x808080)) == "oklch(0.5999 0 0)")
    }

    /// ⇧ 依次换一圈回到开头
    @Test func nextCycles() {
        var f = ColorFormat.hex, seen: [ColorFormat] = []
        for _ in ColorFormat.allCases { seen.append(f); f = f.next }
        #expect(seen == [.hex, .rgb, .hsl, .oklch])
        #expect(f == .hex)
    }

    /// 写出去的色值读回来还是同一个颜色：HEX、RGB 完全一样，OKLCH 最多差 1，HSL 按惯例取整数最多差 3
    @Test func readsBackWhatItWrites() throws {
        let tolerance: [ColorFormat: Int] = [.hex: 0, .rgb: 0, .hsl: 3, .oklch: 1]
        for r in stride(from: 0, through: 255, by: 17) { for g in stride(from: 0, through: 255, by: 17) { for b in stride(from: 0, through: 255, by: 17) {
            let c = RGBA(hex: UInt32(r << 16 | g << 8 | b))
            for f in ColorFormat.allCases {
                let back = try #require(ColorText.parse(f.string(c)), "\(f.string(c))")
                let off = [(back.r, r), (back.g, g), (back.b, b)].map { abs(Int(($0.0 * 255).rounded()) - $0.1) }.max()!
                #expect(off <= tolerance[f]!, "\(f.string(c)) 差 \(off)")
            }
        } } }
    }

    @Test func parsesCommonWritings() {
        #expect(ColorText.parse("rgb(255 59 48)") == red)
        #expect(ColorText.parse("RGB(255,59,48)") == red)
        #expect(ColorText.parse("rgb(255 59 48 / 50%)")?.a == 0.5)
        #expect(ColorText.parse("hsl(0deg 100% 50%)") == RGBA(hex: 0xFF0000))
        #expect(ColorText.parse("hsla(120, 100%, 50%, 0.5)")?.a == 0.5)
        #expect(ColorText.parse("oklch(100% 0 0)") == RGBA(hex: 0xFFFFFF))
    }

    @Test func rejectsOthers() {
        for s in ["", "rgb", "rgb()", "rgb(1, 2)", "rgb(300, 0, 0)", "hsl(0, 200%, 50%)", "hsl(a, b, c)", "oklch(nan 0 0)", "oklch(2 0 0)",
                  "rgb(1, 2, 3) 和别的字", "hslx(1, 2%, 3%)", "#12", "color(1 2 3)", "rgb(1, 2, 3, 4, 5)", "rgb(inf, 0, 0)"] {
            #expect(ColorText.parse(s) == nil, "\(s)")
        }
    }
}

/// 剪贴板历史里的颜色值显示成色块
struct ClipboardColorTests {
    private func item(_ text: String, _ kind: ClipboardItem.Kind = .text) -> ClipboardItem {
        ClipboardItem(id: 1, kind: kind, text: text, payloadPath: nil, fileURLs: [], sourceBundleID: nil, contentHash: "h",
                      createdAt: Date(), lastUsedAt: Date(), pinned: false)
    }

    @Test func colorItems() {
        let red = RGBA(hex: 0xFF3B30)
        #expect(item("#FF3B30").color == red)
        #expect(item("rgb(255, 59, 48)\n").color == red)
        #expect(item("hsl(0, 100%, 50%)", .richText).color == RGBA(hex: 0xFF0000))
        #expect(item("oklch(0.654 0.232 28.7)").color != nil)
    }

    @Test func otherItems() {
        #expect(item("hello").color == nil)
        #expect(item("修 #FF3B30 这个颜色").color == nil)
        #expect(item("#FF3B30", .files).color == nil)
        #expect(item("#" + String(repeating: "F", count: 2_000_000)).color == nil)
    }
}
