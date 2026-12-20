import Testing
import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import Knot

/// 给 AI 用的几条：识别剪贴板里的图、看文件信息、发通知
struct KnotCLIMoreTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-cli-more-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func run(_ args: [String], cwd: URL, clipboard: CGImage? = nil, open: @escaping (URL) -> Bool = { _ in true }) async -> (code: Int32, out: String, err: String) {
        var out = "", err = ""
        let code = await KnotCLI.run(args, cwd: cwd, clipboard: { clipboard }, out: { out += $0 + "\n" }, err: { err += $0 + "\n" }, open: open)
        return (code, out, err)
    }

    private func textImage(_ text: String) -> CGImage {
        let ctx = CGContext(data: nil, width: 900, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: 900, height: 200))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        (text as NSString).draw(at: CGPoint(x: 30, y: 70), withAttributes: [.font: NSFont.systemFont(ofSize: 48)])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    // MARK: 剪贴板

    /// knot ocr 不给文件：识别剪贴板里的图（截图后直接用）
    @Test func ocrReadsClipboard() async throws {
        let r = await run(["ocr", "--json"], cwd: URL(fileURLWithPath: "/tmp"), clipboard: textImage("Hello Clipboard 42"))
        #expect(r.code == 0, "\(r.err)")
        let arr = try #require(try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [[String: Any]])
        #expect(arr[0]["input"] as? String == "clipboard")
        #expect((arr[0]["text"] as? String)?.contains("Hello Clipboard 42") == true)
    }

    @Test func clipboardWithoutImage() async throws {
        let r = await run(["ocr"], cwd: URL(fileURLWithPath: "/tmp"), clipboard: nil)
        #expect(r.code == 1)
        #expect(r.err.contains("剪贴板里没有图片"))
    }

    /// knot scan --clipboard：读剪贴板里图片上的二维码（不带 --clipboard、不给图片仍是框选屏幕）
    @Test func scanReadsClipboard() async throws {
        let qr = try #require(QRCodeImage.make("from clipboard", pixels: 300))
        var opened: [URL] = []
        let r = await run(["scan", "--clipboard"], cwd: URL(fileURLWithPath: "/tmp"), clipboard: qr, open: { opened.append($0); return true })
        #expect(r.code == 0, "\(r.err)")
        #expect(r.out == "from clipboard\n")
        #expect(opened.isEmpty)
    }

    // MARK: info

    @Test func infoForImage() async throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let f = d.appendingPathComponent("a.png")
        let dest = CGImageDestinationCreateWithURL(f as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, textImage("x"), nil); CGImageDestinationFinalize(dest)
        let r = await run(["info", "a.png", "--json"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        let o = try #require((try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [[String: Any]])?.first)
        #expect(o["kind"] as? String == "image")
        #expect(o["width"] as? Int == 900 && o["height"] as? Int == 200)
        #expect(o["format"] as? String == "png")
        #expect((o["bytes"] as? Int ?? 0) > 0)
        let plain = await run(["info", "a.png"], cwd: d)
        #expect(plain.out.contains("900×200"))
    }

    @Test func infoForVideo() async throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let v = d.appendingPathComponent("rec.mov")
        try await MediaConverterTests.makeVideo(v, w: 640, h: 360, frames: 30)
        let r = await run(["info", "rec.mov", "--json"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        let o = try #require((try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [[String: Any]])?.first)
        #expect(o["kind"] as? String == "video")
        #expect(o["width"] as? Int == 640 && o["height"] as? Int == 360)
        #expect(abs((o["duration"] as? Double ?? 0) - 1.0) < 0.1)
        #expect(o["codec"] as? String == "h264")
        #expect(o["audio"] as? Bool == false)
        #expect(abs((o["fps"] as? Double ?? 0) - 30) < 1)
    }

    @Test func infoMissingFile() async throws {
        let r = await run(["info", "nope.png"], cwd: URL(fileURLWithPath: "/tmp"))
        #expect(r.code == 1)
    }

    // MARK: notify

    /// 交给正在运行的 Knot 发（通知要用 App 的身份）
    @Test func notifyOpensApp() async throws {
        var opened: [URL] = []
        let r = await run(["notify", "任务跑完了", "--title", "Claude Code"], cwd: URL(fileURLWithPath: "/tmp"), open: { opened.append($0); return true })
        #expect(r.code == 0, "\(r.err)")
        let url = try #require(opened.first)
        #expect(KnotURL.action(url) == .notify(title: "Claude Code", body: "任务跑完了"))
        #expect(await run(["notify"], cwd: URL(fileURLWithPath: "/tmp")).code == 2)
        #expect(KnotURL.action(URL(string: "knot://notify?body=hi")!) == .notify(title: "Knot", body: "hi"))
    }
}
