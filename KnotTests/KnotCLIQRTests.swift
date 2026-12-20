import Testing
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import Knot

/// 命令行里的二维码：knot qr 生成、knot scan 读
struct KnotCLIQRTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-cli-qr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func run(_ args: [String], cwd: URL, stdin: String? = nil, open: @escaping (URL) -> Bool = { _ in true }) async -> (code: Int32, out: String, err: String) {
        var out = "", err = ""
        let code = await KnotCLI.run(args, cwd: cwd, out: { out += $0 + "\n" }, err: { err += $0 + "\n" }, open: open, stdin: { stdin })
        return (code, out, err)
    }

    private func image(_ url: URL) throws -> CGImage {
        let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    /// 生成：默认 qr.png，重名加编号；扫得回原文
    @Test func makesPNG() async throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let r = await run(["qr", "https://github.com/jackPanyj/knot", "你好"], cwd: dir)
        #expect(r.code == 0, "\(r.err)")
        let file = dir.appendingPathComponent("qr.png")
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(CodeFinder.codes(in: try image(file)) == ["https://github.com/jackPanyj/knot 你好"])
        #expect(r.out.contains("qr.png"))
        let again = await run(["qr", "second"], cwd: dir)
        #expect(again.code == 0)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("qr 2.png").path))
    }

    /// -o、--size、--json；没给内容时读管道
    @Test func optionsAndStdin() async throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let r = await run(["qr", "-o", "code.png", "--size", "300", "--json"], cwd: dir, stdin: "from pipe\n")
        #expect(r.code == 0, "\(r.err)")
        let file = dir.appendingPathComponent("code.png")
        let img = try image(file)
        #expect(img.width >= 300)
        #expect(CodeFinder.codes(in: img) == ["from pipe"])
        let obj = try #require(try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [String: Any])
        #expect(obj["output"] as? String == file.resolvingSymlinksInPath().path)
        #expect(obj["text"] as? String == "from pipe")
    }

    @Test func qrUsageErrors() async throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        #expect(await run(["qr"], cwd: dir).code == 2)
        let long = await run(["qr", String(repeating: "长", count: 3000)], cwd: dir)
        #expect(long.code == 1)
        #expect(long.err.contains("太长"))
    }

    /// 读：打印内容；没有二维码也算跑完（退出码 0），但说一声
    @Test func scansFiles() async throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        _ = await run(["qr", "-o", "a.png", "hello scan"], cwd: dir)
        let blank = dir.appendingPathComponent("blank.png")
        let ctx = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        let dest = CGImageDestinationCreateWithURL(blank as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)

        let one = await run(["scan", "a.png"], cwd: dir)
        #expect(one.code == 0, "\(one.err)")
        #expect(one.out == "hello scan\n")
        let many = await run(["scan", "a.png", "blank.png", "--json"], cwd: dir)
        #expect(many.code == 0)
        let arr = try #require(try JSONSerialization.jsonObject(with: Data(many.out.utf8)) as? [[String: Any]])
        #expect(arr[0]["codes"] as? [String] == ["hello scan"])
        #expect(arr[1]["codes"] as? [String] == [])
        #expect(arr[1]["status"] as? String == "done")
        let none = await run(["scan", "blank.png"], cwd: dir)
        #expect(none.code == 0)
        #expect(none.out.contains("没找到二维码"))
    }

    /// 不给图片：让正在运行的 Knot 框选屏幕上的二维码
    @Test func scanWithoutFilesOpensApp() async throws {
        var opened: [URL] = []
        let r = await run(["scan"], cwd: URL(fileURLWithPath: "/tmp"), open: { opened.append($0); return true })
        #expect(r.code == 0)
        #expect(opened == [URL(string: "knot://scan-qr")!])
        #expect(KnotURL.action(URL(string: "knot://scan-qr")!) == .scanQR)
    }
}
