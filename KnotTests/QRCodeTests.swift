import Testing
import AppKit
@testable import Knot

/// 识别结果里的链接、二维码
struct CodeFinderTests {
    @Test func linksInText() {
        let f = CodeFinder.findings(text: "访问 https://example.com/a?b=1 或者写信到 hi@example.com", codes: [])
        #expect(f.map(\.kind) == [.link, .link])
        #expect(f[0].url?.absoluteString == "https://example.com/a?b=1")
        #expect(f[1].url?.scheme == "mailto")
        #expect(f[1].text == "hi@example.com")
    }

    /// 二维码：网址能打开；两步验证的单独标出来；别的只能复制
    @Test func codes() {
        let f = CodeFinder.findings(text: "", codes: ["https://knot.example/x", "otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP&issuer=GitHub", "WIFI:S:home;T:WPA;P:123;;"])
        #expect(f.map(\.kind) == [.code, .otp, .code])
        #expect(f[0].url?.host == "knot.example")
        #expect(f[1].url == nil)
        #expect(f[2].url == nil)
        #expect(f[2].text == "WIFI:S:home;T:WPA;P:123;;")
    }

    /// 文字里的链接和二维码是同一个：只列一次（二维码那条）
    @Test func dedupes() {
        let f = CodeFinder.findings(text: "扫码或打开 https://knot.example/x", codes: ["https://knot.example/x"])
        #expect(f.count == 1)
        #expect(f[0].kind == .code)
    }

    /// 生成的二维码，系统能认回来
    @Test func generatedCodeRoundTrips() throws {
        let image = try #require(QRCodeImage.make("https://github.com/jackPanyj/knot 你好", pixels: 400))
        #expect(image.width >= 400)
        #expect(CodeFinder.codes(in: image) == ["https://github.com/jackPanyj/knot 你好"])
    }

    @Test func tooLongReturnsNil() {
        #expect(QRCodeImage.make(String(repeating: "长", count: 3000), pixels: 400) == nil)
        #expect(QRCodeImage.make("", pixels: 400) == nil)
    }
}

/// 启动器里输入 qr / 二维码 加内容：生成二维码
@MainActor
struct LauncherQRTests {
    func vm() -> LauncherViewModel {
        LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-qr-\(UUID().uuidString)")!))
    }

    @Test func prefixes() {
        let m = vm()
        m.query = "qr https://example.com"
        #expect(m.items.first == .qr("https://example.com"))
        m.query = "二维码 你好 世界"
        #expect(m.items.first == .qr("你好 世界"))
        m.query = "QR hello"
        #expect(m.items.first == .qr("hello"))
    }

    @Test func needsContent() {
        let m = vm()
        m.query = "qr"
        #expect(!m.items.contains { if case .qr = $0 { true } else { false } })
        m.query = "qrcode"
        #expect(!m.items.contains { if case .qr = $0 { true } else { false } })
    }
}

/// 扫二维码：框选完就结束，不出标注工具条
@MainActor
struct ScanCaptureTests {
    @Test func scanCompletesOnSelection() throws {
        let ctx = CGContext(data: nil, width: 1000, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let screen = FrozenScreen(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, image: ctx.makeImage()!)
        var got: CaptureResult?
        let s = CaptureSession(mode: .scan, settings: AppSettings(defaults: UserDefaults(suiteName: "knot-scan-\(UUID().uuidString)")!)) { got = $0 }
        s.screens = [screen]
        s.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 1)
        s.mouseDragged(to: CGPoint(x: 300, y: 250))
        s.mouseUp(at: CGPoint(x: 300, y: 250))
        let r = try #require(got)
        #expect(r.image.width == 200)
    }
}

/// 两步验证二维码在结果里只显示账号名，不露密钥
struct OTPLabelTests {
    @Test func hidesSecret() {
        let l = OCRResultView.otpLabel("otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP&issuer=GitHub")
        #expect(l == "两步验证账号：GitHub（me）")
        #expect(!l.contains("JBSWY3"))
        #expect(OCRResultView.otpLabel("otpauth://bad") == "两步验证二维码")
    }
}

/// 只找到链接或二维码、没有文字时，结果窗口缩到正好放下这几行
@MainActor
struct OCRPanelSizeTests {
    @Test func compactWhenOnlyFindings() {
        let one = [Finding(kind: .code, text: "https://x", url: URL(string: "https://x"))]
        let compact = OCRResultPanel.contentHeight(text: "", findings: one)
        #expect(compact < 120)
        #expect(OCRResultPanel.contentHeight(text: "", findings: Array(repeating: one[0], count: 5)) > compact)
        #expect(OCRResultPanel.contentHeight(text: "有字", findings: one) == 300)
        #expect(OCRResultPanel.contentHeight(text: "", findings: []) == 300)
    }
}
