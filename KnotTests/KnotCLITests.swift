import Testing
import Foundation
import ImageIO
import CoreText
import AppKit
import UniformTypeIdentifiers
@testable import Knot

/// 命令行 `knot`：同一个可执行文件，带命令参数时不开界面，跑完就退出
struct KnotCLITests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func makePNG(_ url: URL, w: Int = 800, h: Int = 600) {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0..<300 {
            ctx.setFillColor(CGColor(red: Double(i % 7) / 7, green: Double(i % 5) / 5, blue: Double(i % 3) / 3, alpha: 1))
            ctx.fill(CGRect(x: (i * 37) % w, y: (i * 53) % h, width: 40, height: 30))
        }
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
    }

    /// 跑一条命令，收集输出
    private func run(_ args: [String], cwd: URL) async -> (code: Int32, out: String, err: String) {
        var out = "", err = ""
        let code = await KnotCLI.run(args, cwd: cwd, out: { out += $0 + "\n" }, err: { err += $0 + "\n" }, open: { _ in true })
        return (code, out, err)
    }

    // MARK: - 什么时候算命令行

    @Test func detectsCLI() {
        #expect(KnotCLI.isCLI(["compress", "a.mp4"], env: [:]))
        #expect(KnotCLI.isCLI(["--version"], env: [:]))
        #expect(KnotCLI.isCLI([], env: ["KNOT_CLI": "1"]), "安装的 knot 脚本会带这个环境变量，不带参数也算（打印帮助）")
        #expect(!KnotCLI.isCLI([], env: [:]), "双击打开 App 没有参数")
        #expect(!KnotCLI.isCLI(["-NSDocumentRevisionsDebugMode", "YES"], env: [:]), "系统传给 App 的参数不算")
        #expect(!KnotCLI.isCLI(["-psn_0_12345"], env: [:]))
        // 打错的命令也要按命令行处理（报错退出），不能启动第二个带界面的 Knot
        #expect(KnotCLI.isCLI(["frob"], env: [:]))
        #expect(KnotCLI.isCLI(["a.mp4"], env: [:]))
    }

    // MARK: - 解析

    @Test func parsesOptions() throws {
        let cwd = URL(fileURLWithPath: "/Users/u/Desktop")
        let a = try KnotCLI.parse(["compress", "a.mov", "/tmp/b.png", "--size", "720", "--quality", "60", "--json"], cwd: cwd)
        #expect(a.command == .compress)
        #expect(a.files.map(\.path) == ["/Users/u/Desktop/a.mov", "/tmp/b.png"])
        #expect(a.size == 720 && a.quality == 60 && a.json)

        let b = try KnotCLI.parse(["convert", "x.heic", "--to", "JPG", "--max", "1920", "-o", "out.jpg"], cwd: cwd)
        #expect(b.command == .convert && b.to == "jpg" && b.max == 1920)
        #expect(b.output?.path == "/Users/u/Desktop/out.jpg")

        let c = try KnotCLI.parse(["gif", "~/v.mp4", "--fps", "15"], cwd: cwd)
        #expect(c.files.first?.path == NSHomeDirectory() + "/v.mp4")
        #expect(c.fps == 15)
    }

    @Test func rejectsBadUsage() {
        let cwd = URL(fileURLWithPath: "/tmp")
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["compress"], cwd: cwd) }
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["convert", "a.png"], cwd: cwd) }
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["convert", "a.png", "--to", "bmp"], cwd: cwd) }
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["gif", "a.mp4", "--fps", "abc"], cwd: cwd) }
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["compress", "a.mp4", "b.mp4", "-o", "x.mp4"], cwd: cwd) }
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["compress", "a.mp4", "--bogus"], cwd: cwd) }
        #expect(throws: KnotCLI.UsageError.self) { try KnotCLI.parse(["frobnicate"], cwd: cwd) }
    }

    // MARK: - 运行

    @Test func helpAndVersion() async throws {
        let d = try tempDir()
        let h = await run(["help"], cwd: d)
        #expect(h.code == 0)
        for cmd in ["compress", "convert", "gif", "ocr", "capture"] { #expect(h.out.contains(cmd)) }
        let v = await run(["--version"], cwd: d)
        #expect(v.code == 0 && v.out.trimmingCharacters(in: .whitespacesAndNewlines) == UpdateChecker.currentVersion)
        let bad = await run(["compress"], cwd: d)
        #expect(bad.code == 2 && !bad.err.isEmpty)
    }

    @Test func convertImageWithJSON() async throws {
        let d = try tempDir()
        makePNG(d.appendingPathComponent("shot.png"))
        let r = await run(["convert", "shot.png", "--to", "jpg", "--json"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [[String: Any]])
        #expect(json.count == 1)
        #expect(json[0]["status"] as? String == "done")
        #expect(json[0]["output"] as? String == d.appendingPathComponent("shot.jpg").path)
        #expect((json[0]["before"] as? Int ?? 0) > 0 && (json[0]["after"] as? Int ?? 0) > 0)
        #expect(FileManager.default.fileExists(atPath: d.appendingPathComponent("shot.jpg").path))
    }

    /// -o 指定输出位置；目标已存在就替换（是用户自己点名的路径）
    @Test func outputPath() async throws {
        let d = try tempDir()
        makePNG(d.appendingPathComponent("a.png"))
        try FileManager.default.createDirectory(at: d.appendingPathComponent("out"), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: d.appendingPathComponent("out/final.heic"))
        let r = await run(["convert", "a.png", "--to", "heic", "-o", "out/final.heic"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        let src = try #require(CGImageSourceCreateWithURL(d.appendingPathComponent("out/final.heic") as CFURL, nil))
        #expect(CGImageSourceGetType(src) as String? == UTType.heic.identifier)
        #expect(!FileManager.default.fileExists(atPath: d.appendingPathComponent("a.heic").path), "移走了，原位置不留")
        // -o 是文件夹：放进去，用默认名字
        let r2 = await run(["convert", "a.png", "--to", "jpg", "-o", "out"], cwd: d)
        #expect(r2.code == 0)
        #expect(FileManager.default.fileExists(atPath: d.appendingPathComponent("out/a.jpg").path))
    }

    /// -o 是文件夹：用原文件名放进去（原文件旁边重名加的「 2」不能带过去）；文件夹里重名才加编号，不替换
    @Test func outputFolderUsesOriginalName() async throws {
        let d = try tempDir()
        makePNG(d.appendingPathComponent("icon.png"))
        try FileManager.default.createDirectory(at: d.appendingPathComponent("out"), withIntermediateDirectories: true)
        let r = await run(["convert", "icon.png", "--to", "png", "-o", "out/"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        #expect(FileManager.default.fileExists(atPath: d.appendingPathComponent("out/icon.png").path), "\(r.out)")
        let r2 = await run(["convert", "icon.png", "--to", "png", "-o", "out"], cwd: d)
        #expect(r2.code == 0)
        #expect(FileManager.default.fileExists(atPath: d.appendingPathComponent("out/icon 2.png").path), "\(r2.out)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: d.path).sorted() == ["icon.png", "out"], "原文件旁边不留东西")
    }

    /// 输出的路径统一解开符号链接（/tmp 和 /private/tmp 不混着出现），脚本和 AI 才好比对
    @Test func pathsAreCanonical() async throws {
        let d = try tempDir()
        makePNG(d.appendingPathComponent("a.png"))
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("knot-link-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: d)
        defer { try? FileManager.default.removeItem(at: link) }
        let r = await run(["convert", "a.png", "--to", "jpg", "--json", "-o", "b.jpg"], cwd: link)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [[String: Any]])
        let real = d.resolvingSymlinksInPath().path
        #expect(json[0]["input"] as? String == real + "/a.png")
        #expect(json[0]["output"] as? String == real + "/b.jpg")
    }

    /// 一个成功一个失败：退出码 1，错误写到 stderr，成功的照样完成
    @Test func partialFailure() async throws {
        let d = try tempDir()
        makePNG(d.appendingPathComponent("ok.png"))
        try Data("x".utf8).write(to: d.appendingPathComponent("bad.png"))
        let r = await run(["convert", "ok.png", "bad.png", "missing.png", "--to", "jpg"], cwd: d)
        #expect(r.code == 1)
        #expect(r.out.contains("ok.jpg"))
        #expect(r.err.contains("bad.png") && r.err.contains("missing.png"))
    }

    @Test func compressVideoAndGIF() async throws {
        let d = try tempDir()
        let v = d.appendingPathComponent("rec.mov")
        try await MediaConverterTests.makeVideo(v, w: 640, h: 360, frames: 30)
        // 纯色测试视频压不小：--force 照样留下结果
        let c = await run(["compress", "rec.mov", "--force", "--json"], cwd: d)
        #expect(c.code == 0, "\(c.err)")
        #expect(c.out.contains("rec.mp4"))
        let skipped = await run(["compress", "rec.mov", "--json"], cwd: d)
        #expect(skipped.code == 0, "没变小不算失败")
        #expect(skipped.out.contains("\"skipped\""))
        let g = await run(["gif", "rec.mov", "--fps", "5", "--size", "320"], cwd: d)
        #expect(g.code == 0, "\(g.err)")
        let src = try #require(CGImageSourceCreateWithURL(d.appendingPathComponent("rec.gif") as CFURL, nil))
        let p = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        #expect(p[kCGImagePropertyPixelWidth] as? Int == 320)
    }

    @Test func compressImageKeepsFormat() async throws {
        let d = try tempDir()
        makePNG(d.appendingPathComponent("big.png"), w: 2000, h: 1000)
        let r = await run(["compress", "big.png", "--max", "500", "--force"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        let src = try #require(CGImageSourceCreateWithURL(d.appendingPathComponent("big 2.png") as CFURL, nil))
        let p = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        #expect(p[kCGImagePropertyPixelWidth] as? Int == 500)
    }

    @Test func ocrPrintsText() async throws {
        let d = try tempDir()
        let url = d.appendingPathComponent("text.png")
        let ctx = CGContext(data: nil, width: 600, height: 160, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 160))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Hello Knot 123", attributes: [
            .font: CTFontCreateWithName("Helvetica" as CFString, 56, nil),
            .foregroundColor: CGColor(red: 0, green: 0, blue: 0, alpha: 1)]))
        ctx.textPosition = CGPoint(x: 30, y: 55)
        CTLineDraw(line, ctx)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        let r = await run(["ocr", "text.png"], cwd: d)
        #expect(r.code == 0, "\(r.err)")
        #expect(r.out.contains("Hello Knot 123"), "\(r.out)")
    }

    /// 截图、录屏这些要界面的动作：转给正在运行的 Knot（knot:// 网址）
    @Test func uiActionsOpenURL() async throws {
        var opened: [URL] = []
        var out = ""
        let code = await KnotCLI.run(["capture"], cwd: URL(fileURLWithPath: "/tmp"), out: { out += $0 }, err: { _ in }, open: { opened.append($0); return true })
        #expect(code == 0)
        #expect(opened == [URL(string: "knot://capture")!])
    }

    // MARK: - knot:// 网址

    @Test func urlActions() {
        #expect(KnotURL.action(URL(string: "knot://capture")!) == .hotkey(.capture))
        #expect(KnotURL.action(URL(string: "knot://record")!) == .hotkey(.record))
        #expect(KnotURL.action(URL(string: "knot://capture-translate")!) == .hotkey(.captureTranslate))
        #expect(KnotURL.action(URL(string: "knot://translate")!) == .hotkey(.inputTranslate))
        #expect(KnotURL.action(URL(string: "knot://launcher")!) == .hotkey(.launcher))
        #expect(KnotURL.action(URL(string: "knot://captions")!) == .captions)
        #expect(KnotURL.action(URL(string: "knot://convert?file=/tmp/a.png&file=/tmp/b%20c.mov")!)
                == .convert([URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b c.mov")]))
        // 剪贴板、两步验证码不开放给外部
        #expect(KnotURL.action(URL(string: "knot://clipboard")!) == nil)
        #expect(KnotURL.action(URL(string: "knot://twofactor")!) == nil)
        #expect(KnotURL.action(URL(string: "https://capture")!) == nil)
    }

    // MARK: - 安装

    /// 装的是一个小脚本（不是软链接：软链接过去 App 找不到自己的资源）
    @Test func installsLauncherScript() throws {
        let d = try tempDir()
        let readonly = d.appendingPathComponent("ro")
        try FileManager.default.createDirectory(at: readonly, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readonly.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readonly.path) }
        let bin = d.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let exe = URL(fileURLWithPath: "/Applications/Knot.app/Contents/MacOS/Knot")

        let dest = try #require(CLIInstaller.install(executable: exe, candidates: [readonly, bin]))
        #expect(dest == bin.appendingPathComponent("knot"))
        let script = try String(contentsOf: dest, encoding: .utf8)
        #expect(script.contains("KNOT_CLI=1"))
        #expect(script.contains("exec \"/Applications/Knot.app/Contents/MacOS/Knot\" \"$@\""))
        #expect(FileManager.default.isExecutableFile(atPath: dest.path))
        #expect(CLIInstaller.installed(in: [readonly, bin]) == dest)
        #expect(CLIInstaller.installed(in: [readonly]) == nil)
        #expect(CLIInstaller.install(executable: exe, candidates: [readonly]) == nil, "都写不进去返回 nil，界面再走管理员授权")
    }

    @Test func installsSkill() throws {
        let d = try tempDir()
        let file = try CLIInstaller.installSkill(into: d.appendingPathComponent("skills"))
        #expect(file.path.hasSuffix("skills/knot/SKILL.md"))
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.hasPrefix("---\nname: knot\n"))
        for cmd in ["knot compress", "knot convert", "knot gif", "knot ocr", "--json"] { #expect(text.contains(cmd), "\(cmd)") }
    }
}
