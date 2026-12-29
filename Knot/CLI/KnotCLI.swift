import Foundation
import ImageIO
import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// 命令行 `knot`：和 App 是同一个可执行文件。带命令参数运行时不开界面，做完就退出。
/// 压缩、转格式、转 GIF、识别文字、生成和读取二维码直接在这个进程里做；截图、录屏这些要界面的动作转给正在运行的 Knot（knot:// 网址）。
/// 两步验证码、剪贴板历史不开放。
enum KnotCLI {
    enum Command: String, CaseIterable, Sendable {
        case compress, convert, gif, ocr, qr, scan, info
        case capture, record, color, captions, launcher, notify
        case skill, help, version
        /// 要界面的动作 → knot:// 网址
        var uiURL: URL? {
            switch self {
            case .capture, .record, .captions, .launcher: URL(string: "knot://\(rawValue)")
            case .color: URL(string: "knot://pick-color")
            case .scan: URL(string: "knot://scan-qr")   // 不给图片时：框选屏幕上的二维码
            default: nil
            }
        }
    }

    struct Invocation: Equatable, Sendable {
        var command: Command
        var files: [URL] = []
        /// 原样的位置参数（knot qr 的内容不是路径）
        var texts: [String] = []
        var to: String?
        var quality: Int?
        var max: Int?
        var size: Int?
        var fps: Int?
        var output: URL?
        var json = false
        var force = false
        var install = false
        var dir: URL?
        /// ocr / scan 读剪贴板里的图
        var clipboard = false
        /// notify 的标题
        var title: String?
        /// capture / record 不用人框选，直接整屏
        var full = false
        /// record --full 录几秒
        var duration: Int?
    }

    struct UsageError: Error, Equatable { let message: String }

    static let convertTargets = ["jpg", "png", "heic", "mp4", "gif"]

    /// 安装的 knot 脚本启动的（KNOT_CLI=1），或者第一个参数不是选项（打错的命令也算，报错退出，不能开出第二个 Knot）。
    /// 系统启动 App 只会带 -NSxxx、-psn_ 这类参数
    static func isCLI(_ args: [String], env: [String: String]) -> Bool {
        if env["KNOT_CLI"] == "1" { return true }
        guard let first = args.first else { return false }
        return !first.hasPrefix("-") || ["--help", "-h", "--version", "-v"].contains(first)
    }

    static func resolve(_ path: String, cwd: URL) -> URL {
        if path == "~" { return URL(fileURLWithPath: NSHomeDirectory()) }
        if path.hasPrefix("~/") { return URL(fileURLWithPath: NSHomeDirectory() + String(path.dropFirst(1))) }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        return cwd.appendingPathComponent(path).standardizedFileURL
    }

    static func parse(_ args: [String], cwd: URL) throws -> Invocation {
        guard let first = args.first else { return Invocation(command: .help) }
        let cmd: Command
        switch first {
        case "--help", "-h": cmd = .help
        case "--version", "-v": cmd = .version
        default:
            guard let c = Command(rawValue: first) else { throw UsageError(message: String(localized: "不认识的命令：\(first)。输入 knot help 查看全部命令")) }
            cmd = c
        }
        var inv = Invocation(command: cmd)
        var rest = Array(args.dropFirst())
        func value(_ name: String) throws -> String {
            guard !rest.isEmpty else { throw UsageError(message: String(localized: "\(name) 后面要跟一个值")) }
            return rest.removeFirst()
        }
        func number(_ name: String, _ range: ClosedRange<Int>) throws -> Int {
            let v = try value(name)
            guard let n = Int(v), range.contains(n) else {
                throw UsageError(message: String(localized: "\(name) 要填 \(range.lowerBound)～\(range.upperBound) 的整数，收到的是 \(v)"))
            }
            return n
        }
        while !rest.isEmpty {
            let a = rest.removeFirst()
            switch a {
            case "--to": inv.to = try value(a).lowercased().replacingOccurrences(of: "jpeg", with: "jpg")
            case "--quality", "-q": inv.quality = try number(a, 1...100)
            case "--max": inv.max = try number(a, 16...20000)
            case "--size": inv.size = try number(a, 16...8000)
            case "--fps": inv.fps = try number(a, 1...50)
            case "-o", "--output": inv.output = resolve(try value(a), cwd: cwd)
            case "--dir": inv.dir = resolve(try value(a), cwd: cwd)
            case "--json": inv.json = true
            case "--force", "-f": inv.force = true
            case "--clipboard": inv.clipboard = true
            case "--title": inv.title = try value(a)
            case "--full": inv.full = true
            case "--duration": inv.duration = try number(a, UnattendedCapture.durations)
            case "install" where cmd == .skill: inv.install = true
            default:
                if a.hasPrefix("-") && a.count > 1 { throw UsageError(message: String(localized: "不认识的选项：\(a)")) }
                inv.files.append(resolve(a, cwd: cwd))
                inv.texts.append(a)
            }
        }
        switch cmd {
        case .compress, .convert, .gif, .info:
            if inv.files.isEmpty { throw UsageError(message: String(localized: "要给至少一个文件，比如 knot \(cmd.rawValue) 录屏.mov")) }
            if inv.output != nil && inv.files.count > 1 { throw UsageError(message: String(localized: "-o 只能用在一个文件上")) }
        case .notify:
            if inv.texts.isEmpty { throw UsageError(message: String(localized: "notify 要给消息，比如 knot notify \"任务跑完了\" --title \"Claude Code\"")) }
        case .ocr:
            if inv.output != nil && inv.files.count > 1 { throw UsageError(message: String(localized: "-o 只能用在一个文件上")) }
        case .scan:
            if inv.output != nil { throw UsageError(message: String(localized: "scan 不写文件，不用 -o")) }
        case .capture, .record:
            if !inv.full, inv.output != nil || inv.duration != nil { throw UsageError(message: String(localized: "-o、--duration 要和 --full 一起用")) }
            if cmd == .capture, inv.duration != nil { throw UsageError(message: String(localized: "--duration 只用在 knot record --full 上")) }
            if cmd == .record, inv.full, inv.duration == nil {
                throw UsageError(message: String(localized: "整屏录屏要说录几秒，比如 knot record --full --duration 10"))
            }
        default: break
        }
        if inv.full || inv.duration != nil, cmd != .capture, cmd != .record {
            throw UsageError(message: String(localized: "--full、--duration 只用在 capture 和 record 上"))
        }
        if cmd == .convert {
            guard let to = inv.to else { throw UsageError(message: String(localized: "convert 要用 --to 指定目标格式：\(convertTargets.joined(separator: "、"))")) }
            guard convertTargets.contains(to) else {
                throw UsageError(message: String(localized: "不支持转成 \(to)，可以是：\(convertTargets.joined(separator: "、"))"))
            }
        }
        return inv
    }

    // MARK: - 运行

    /// 进程入口：打印到终端，返回退出码（0 成功，1 有文件失败，2 用法错误）
    /// 剪贴板里的图：图片本身（截图复制的），或者复制的图片文件
    static func clipboardImage() -> CGImage? {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let u = urls.first,
           let src = CGImageSourceCreateWithURL(u as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) { return img }
        for t in [NSPasteboard.PasteboardType.png, .tiff] {
            if let d = pb.data(forType: t), let src = CGImageSourceCreateWithData(d as CFData, nil),
               let img = CGImageSourceCreateImageAtIndex(src, 0, nil) { return img }
        }
        return nil
    }

    static func main(_ args: [String]) async -> Int32 {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return await run(args, cwd: cwd,
                         clipboard: clipboardImage,
                         out: { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) },
                         err: { FileHandle.standardError.write(Data(($0 + "\n").utf8)) },
                         open: openInApp,
                         // 管道进来的才读（pbpaste | knot qr）；在终端里直接敲不等输入
                         stdin: { isatty(0) == 0 ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : nil })
    }

    struct FileResult {
        enum Status: String { case done, skipped, failed }
        let input: URL
        var output: URL?
        var status: Status
        var before: Int64?
        var after: Int64?
        var message: String?
        var text: String?
        /// knot scan 读到的二维码 / 条形码
        var codes: [String]?
    }

    static func run(_ args: [String], cwd: URL, clipboard: () -> CGImage? = { nil }, out: (String) -> Void, err: (String) -> Void, open: (URL) -> Bool,
                    stdin: () -> String? = { nil }, mailbox: UnattendedCapture.Mailbox = .standard, patience: UnattendedCapture.Patience = .init()) async -> Int32 {
        let inv: Invocation
        do { inv = try parse(args, cwd: cwd) } catch let e as UsageError {
            err("knot: " + e.message)
            return 2
        } catch { return 2 }

        switch inv.command {
        case .help:
            out(help)
            return 0
        case .version:
            out(UpdateChecker.currentVersion)
            return 0
        case .skill:
            if inv.install {
                do {
                    let file = try CLIInstaller.installSkill(into: inv.dir ?? CLIInstaller.claudeSkillsDirectory)
                    out(String(localized: "已安装：\(file.path)"))
                    return 0
                } catch {
                    err("knot: " + error.localizedDescription)
                    return 1
                }
            }
            guard let text = CLIInstaller.skillText else { err("knot: SKILL.md missing"); return 1 }
            out(text)
            return 0
        case .qr:
            return makeQR(inv, cwd: cwd, stdin: stdin, out: out, err: err)
        case .ocr where inv.files.isEmpty, .scan where inv.clipboard:
            // 不给文件的 ocr、scan --clipboard：认剪贴板里的图
            guard let image = clipboard() else {
                err("knot: " + String(localized: "剪贴板里没有图片（先截图复制，或复制一张图片）"))
                return 1
            }
            var r = FileResult(input: URL(string: "clipboard:")!, status: .done)
            if inv.command == .ocr {
                do { r.text = try await TextRecognizer.recognize(image) } catch {
                    r.status = .failed
                    r.message = error.localizedDescription
                }
            } else { r.codes = CodeFinder.codes(in: image) }
            if inv.json { out(json([r], ocr: inv.command == .ocr)) } else { report(r, ocr: inv.command == .ocr, many: false, out: out, err: err) }
            return r.status == .failed ? 1 : 0
        case .info:
            var items: [[String: Any]] = []
            var failed = false
            for file in inv.files {
                let d = await info(file)
                if d["status"] as? String == "failed" { failed = true }
                items.append(d)
                if !inv.json {
                    if let line = d["line"] as? String { out(line) } else { err("knot: \(file.path): \(d["message"] as? String ?? "")") }
                }
            }
            if inv.json {
                let clean = items.map { $0.filter { $0.key != "line" } }
                let data = (try? JSONSerialization.data(withJSONObject: clean, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("[]".utf8)
                out(String(decoding: data, as: UTF8.self))
            }
            return failed ? 1 : 0
        case .notify:
            var c = URLComponents()
            c.scheme = "knot"; c.host = "notify"
            c.queryItems = [URLQueryItem(name: "body", value: inv.texts.joined(separator: " "))] + (inv.title.map { [URLQueryItem(name: "title", value: $0)] } ?? [])
            guard let url = c.url, open(url) else { err(String(localized: "knot: 没能打开 Knot")); return 1 }
            return 0
        case .capture where inv.full, .record where inv.full:
            return await captureUnattended(inv, cwd: cwd, mailbox: mailbox, patience: patience, out: out, err: err, open: open)
        case .scan where inv.files.isEmpty, .capture, .record, .color, .captions, .launcher:
            guard let url = inv.command.uiURL, open(url) else {
                err(String(localized: "knot: 没能打开 Knot"))
                return 1
            }
            return 0
        case .compress, .convert, .gif, .ocr, .scan:
            var results: [FileResult] = []
            for file in inv.files {
                let r = await process(file, inv)
                results.append(r)
                if !inv.json { report(r, ocr: inv.command == .ocr, many: inv.files.count > 1, out: out, err: err) }
            }
            if inv.json { out(json(results, ocr: inv.command == .ocr)) }
            return results.contains { $0.status == .failed } ? 1 : 0
        }
    }

    private static func size(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    }

    private static func process(_ file: URL, _ inv: Invocation) async -> FileResult {
        // 路径统一解开符号链接（/tmp 和 /private/tmp 不混着出现）
        var r = FileResult(input: file.resolvingSymlinksInPath(), status: .failed, before: size(file))
        guard FileManager.default.fileExists(atPath: file.path) else {
            r.message = String(localized: "文件不存在")
            return r
        }
        let kind = MediaConverter.kind(of: file)
        do {
            var produced: URL
            let quality = inv.quality.map { Double($0) / 100 }
            switch (inv.command, kind) {
            case (.scan, .image):
                guard let src = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                    throw MediaConverter.ConvertError.unreadable
                }
                r.codes = CodeFinder.codes(in: image)
                r.status = .done
                return r
            case (.ocr, .image):
                guard let src = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                    throw MediaConverter.ConvertError.unreadable
                }
                r.text = try await TextRecognizer.recognize(image)
                r.status = .done
                return r
            case (.compress, .image):
                produced = try MediaConverter.convertImage(file, options: .init(format: nil, quality: quality ?? 0.8, maxEdge: inv.max))
                if !inv.force, !MediaConverter.worthKeeping(original: r.before ?? 0, output: size(produced) ?? 0) {
                    MediaConverter.discard(produced)
                    throw MediaConverter.ConvertError.notSmaller
                }
            case (.compress, .video):
                produced = try await MediaConverter.compressVideo(file, box: inv.size, requireSmaller: !inv.force,
                                                                  quality: quality ?? MediaConverter.compressQuality)
            case (.convert, .image) where ["jpg", "png", "heic"].contains(inv.to ?? ""):
                let format: MediaConverter.ImageFormat = inv.to == "png" ? .png : inv.to == "heic" ? .heic : .jpeg
                produced = try MediaConverter.convertImage(file, options: .init(format: format, quality: quality ?? 0.8, maxEdge: inv.max))
            case (.convert, .video) where inv.to == "mp4":
                produced = try await MediaConverter.convertVideo(file, target: .mp4)
            case (.convert, .video) where inv.to == "gif", (.gif, .video):
                produced = try await MediaConverter.makeGIF(file, options: .init(fps: inv.fps ?? 10, maxEdge: inv.size ?? inv.max ?? 720))
            default:
                r.message = kind == nil ? String(localized: "不支持这种文件") : String(localized: "这种文件不能这样转")
                return r
            }
            if let dest = inv.output { produced = try move(produced, to: dest, input: file) }
            r.output = produced.resolvingSymlinksInPath()
            r.after = size(produced)
            r.status = .done
        } catch MediaConverter.ConvertError.notSmaller {
            r.status = .skipped
            r.message = MediaConverter.ConvertError.notSmaller.localizedDescription
        } catch {
            r.message = error.localizedDescription
        }
        return r
    }

    /// -o：是文件夹就用原文件名放进去（重名加编号，不替换）；是文件路径就用这个名字，已有的替换掉（用户自己点名的）
    static func move(_ produced: URL, to dest: URL, input: URL) throws -> URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        var target = dest
        if fm.fileExists(atPath: dest.path, isDirectory: &isDir), isDir.boolValue {
            target = MediaConverter.outputURL(for: dest.appendingPathComponent(input.lastPathComponent), ext: produced.pathExtension)
        }
        if target.standardizedFileURL == produced.standardizedFileURL { return produced }
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fm.fileExists(atPath: target.path) else { try fm.moveItem(at: produced, to: target); return target }
        // 要覆盖的：先放到同一个文件夹里，再一次换掉，中途出错原来的文件还在
        let staged = target.deletingLastPathComponent().appendingPathComponent(".knot-\(UUID().uuidString).\(target.pathExtension)")
        try fm.moveItem(at: produced, to: staged)
        do { _ = try fm.replaceItemAt(target, withItemAt: staged, options: .usingNewMetadataOnly) } catch {
            try? fm.moveItem(at: staged, to: produced)
            throw error
        }
        return target
    }

    /// 剪贴板来的显示成 clipboard
    private static func name(_ u: URL) -> String { u.scheme == "clipboard" ? "clipboard" : u.path }

    private static func report(_ r: FileResult, ocr: Bool, many: Bool, out: (String) -> Void, err: (String) -> Void) {
        switch r.status {
        case .done:
            if let codes = r.codes {
                if many { out("==> \(r.input.path) <==") }
                out(codes.isEmpty ? String(localized: "没找到二维码") : codes.joined(separator: "\n"))
            } else if ocr {
                if many { out("==> \(r.input.path) <==") }
                out(r.text ?? "")
            } else if let o = r.output {
                let change = MediaConverter.sizeChange(from: r.before, to: r.after).map { " (\($0))" } ?? ""
                out("\(r.input.path) → \(o.path)  \(MediaConverter.sizeText(r.before)) → \(MediaConverter.sizeText(r.after))\(change)")
            }
        case .skipped: out("\(r.input.path): \(r.message ?? "")")
        case .failed: err("knot: \(name(r.input)): \(r.message ?? "")")
        }
    }

    private static func json(_ results: [FileResult], ocr: Bool) -> String {
        let items: [[String: Any]] = results.map { r in
            var d: [String: Any] = ["input": name(r.input), "status": r.status.rawValue]
            if let o = r.output { d["output"] = o.path }
            if let b = r.before { d["before"] = b }
            if let a = r.after { d["after"] = a }
            if let m = r.message { d["message"] = m }
            if ocr, let t = r.text { d["text"] = t }
            if let c = r.codes { d["codes"] = c }
            return d
        }
        let data = (try? JSONSerialization.data(withJSONObject: items, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// knot info：图片的尺寸、格式；视频的尺寸、时长、帧率、编码、有没有声音。line 是给人看的一行
    private static func info(_ file: URL) async -> [String: Any] {
        let path = file.resolvingSymlinksInPath().path
        guard FileManager.default.fileExists(atPath: file.path) else { return ["input": path, "status": "failed", "message": String(localized: "文件不存在")] }
        let bytes = size(file)
        var d: [String: Any] = ["input": path, "status": "done", "bytes": bytes ?? 0]
        let sizeText = MediaConverter.sizeText(bytes)
        switch MediaConverter.kind(of: file) {
        case .image?:
            guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
                return ["input": path, "status": "failed", "message": MediaConverter.ConvertError.unreadable.localizedDescription]
            }
            let w = p[kCGImagePropertyPixelWidth] as? Int ?? 0, h = p[kCGImagePropertyPixelHeight] as? Int ?? 0
            let format = (CGImageSourceGetType(src) as String?).flatMap { UTType($0)?.preferredFilenameExtension } ?? file.pathExtension.lowercased()
            let frames = CGImageSourceGetCount(src)
            d["kind"] = "image"; d["width"] = w; d["height"] = h; d["format"] = format
            if frames > 1 { d["frames"] = frames }
            d["line"] = "\(file.lastPathComponent)  " + [String(localized: "图片"), "\(w)×\(h)", format.uppercased(), frames > 1 ? String(localized: "\(frames) 帧") : nil, sizeText]
                .compactMap { $0 }.joined(separator: " · ")
        case .video?:
            let asset = AVURLAsset(url: file)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (natural, transform, fps, formats) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions) else {
                return ["input": path, "status": "failed", "message": MediaConverter.ConvertError.unreadable.localizedDescription]
            }
            let sz = natural.applying(transform)
            let w = Int(abs(sz.width).rounded()), h = Int(abs(sz.height).rounded())
            let seconds = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
            let audio = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
            let codec = formats.first.map { codecName(CMFormatDescriptionGetMediaSubType($0)) } ?? "?"
            d["kind"] = "video"; d["width"] = w; d["height"] = h; d["duration"] = (seconds * 1000).rounded() / 1000
            d["fps"] = (Double(fps) * 100).rounded() / 100; d["codec"] = codec; d["audio"] = audio
            let t = Int(seconds.rounded())
            let dur = t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
            d["line"] = "\(file.lastPathComponent)  " + [String(localized: "视频"), "\(w)×\(h)", "\(Int(Double(fps).rounded())) fps", codec.uppercased(), dur, sizeText,
                                                           audio ? String(localized: "有声音") : String(localized: "无声音")].joined(separator: " · ")
        case nil:
            d["kind"] = "other"
            d["line"] = "\(file.lastPathComponent)  \(sizeText)"
        }
        return d
    }

    /// knot capture --full / record --full：让 Knot 截好、录好，再放到 -o 指定的位置（没给就放当前文件夹，重名加编号）
    private static func captureUnattended(_ inv: Invocation, cwd: URL, mailbox: UnattendedCapture.Mailbox, patience: UnattendedCapture.Patience,
                                          out: (String) -> Void, err: (String) -> Void, open: (URL) -> Bool) async -> Int32 {
        let shot = inv.command == .capture
        let name = shot ? CaptureExporter.fileName(at: Date()) : ScreenRecorder.fileName(for: Date())
        let request = UnattendedCapture.Request(kind: shot ? .capture : .record, seconds: inv.duration)
        var result: [String: Any]
        do {
            let made = try await UnattendedCapture.request(request, mailbox: mailbox, patience: patience, open: open)
            defer { mailbox.discard(request) }
            let path = try move(made, to: inv.output ?? cwd, input: URL(fileURLWithPath: name)).resolvingSymlinksInPath().path
            if !inv.json { out(path) }
            result = ["status": "done", "output": path]
        } catch {
            if !inv.json { err("knot: " + error.localizedDescription) }
            result = ["status": "failed", "message": error.localizedDescription]
        }
        if inv.json {
            let data = (try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
            out(String(decoding: data, as: UTF8.self))
        }
        return result["status"] as? String == "done" ? 0 : 1
    }

    /// 视频编码的四字码 → 常见名字
    static func codecName(_ code: FourCharCode) -> String {
        let s = String(bytes: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "?"
        switch s {
        case "avc1", "avc3": return "h264"
        case "hvc1", "hev1": return "hevc"
        case "ap4h", "ap4x", "apch", "apcn", "apcs", "apco": return "prores"
        default: return s
        }
    }

    /// knot qr：内容是参数（多个用空格连起来），没给就读管道；默认存成当前文件夹的 qr.png（重名加编号）
    private static func makeQR(_ inv: Invocation, cwd: URL, stdin: () -> String?, out: (String) -> Void, err: (String) -> Void) -> Int32 {
        var text = inv.texts.joined(separator: " ")
        if text.isEmpty, let piped = stdin() { text = piped.trimmingCharacters(in: .newlines) }
        guard !text.isEmpty else {
            err("knot: " + String(localized: "qr 要给内容，比如 knot qr https://example.com，或者 pbpaste | knot qr"))
            return 2
        }
        guard let image = QRCodeImage.make(text, pixels: inv.size ?? 512) else {
            err("knot: " + String(localized: "内容太长，二维码装不下"))
            return 1
        }
        var dest = MediaConverter.outputURL(for: cwd.appendingPathComponent("qr.png"), ext: "png")
        if let o = inv.output {
            var isDir: ObjCBool = false
            dest = FileManager.default.fileExists(atPath: o.path, isDirectory: &isDir) && isDir.boolValue
                ? MediaConverter.outputURL(for: o.appendingPathComponent("qr.png"), ext: "png") : o
        }
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = CGImageDestinationCreateWithURL(dest as CFURL, "public.png" as CFString, 1, nil) else {
            err("knot: " + String(localized: "写不了文件：\(dest.path)")); return 1
        }
        CGImageDestinationAddImage(d, image, nil)
        guard CGImageDestinationFinalize(d) else { err("knot: " + String(localized: "写不了文件：\(dest.path)")); return 1 }
        let path = dest.resolvingSymlinksInPath().path
        if inv.json {
            let obj: [String: Any] = ["output": path, "text": text, "size": image.width]
            let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
            out(String(decoding: data, as: UTF8.self))
        } else {
            out(path)
        }
        return 0
    }

    /// 启动 Knot.app 用的环境变量：去掉 KNOT_CLI，不然它也会当成命令行跑，不开界面
    static func appEnvironment(_ env: [String: String]) -> [String: String] { env.filter { $0.key != "KNOT_CLI" } }

    /// 交给这份 Knot.app 处理 knot:// 网址（没开着会先启动）
    private static func openInApp(_ url: URL) -> Bool {
        var app = Bundle.main.bundleURL
        if app.pathExtension != "app" { app = URL(fileURLWithPath: "/Applications/Knot.app") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", app.path, url.absoluteString]
        p.environment = appEnvironment(ProcessInfo.processInfo.environment)
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    static var help: String {
        String(localized: """
        knot：Knot 的命令行（macOS 菜单栏工具 Knot 自带）

        处理文件（结果存在原文件旁边，不覆盖原文件）：
          knot compress <文件…>               压缩视频（硬件 HEVC）或图片（保持原格式）；没明显变小就不留结果
              --size 1080|720                视频缩到 1080p / 720p
              --quality 1-100                质量，图片默认 80，视频默认 50
              --max <像素>                    图片最长边
              --force                        没变小也保留结果
          knot convert <文件…> --to jpg|png|heic|mp4|gif
              --quality、--max 同上；转 gif 时可用 --fps、--size
          knot gif <视频…> [--fps 10] [--size 720]   转 GIF，--size 是最长边
          knot ocr <图片…>                    识别图片里的文字，打印出来
          knot scan <图片…>                   读出图片里的二维码 / 条形码内容
          knot qr <内容> [--size 512]         生成二维码 PNG（默认存成 qr.png）；不给内容就读管道，比如 pbpaste | knot qr
          knot info <文件…>                   看图片、视频的尺寸、时长、帧率、编码、大小
          knot ocr                           不给图片：识别剪贴板里的图（截图复制后直接用）
          knot scan --clipboard              读剪贴板里图片上的二维码

        通用选项：
          -o, --output <路径>                 只有一个文件时，指定结果放哪（可以是文件夹）
          --json                             输出 JSON，方便脚本和 AI 读取

        让正在运行的 Knot 做事：
          knot capture | record | captions | launcher
          knot capture --full [-o 图片.png]    不用框选，直接截整个主屏幕（要先在 设置 → 通用 里允许命令行截屏和录屏）
          knot record --full --duration 10 [-o 视频.mp4]   直接录整个主屏幕，录满几秒自动停，不录声音
          knot color                         取屏幕上的颜色，点一下就复制（⇧ 换 HEX、RGB、HSL、OKLCH）
          knot scan                          不给图片：框选屏幕上的二维码
          knot notify <消息> [--title <标题>]   发一条系统通知（比如 AI 任务跑完了）

        其他：
          knot skill                         打印给 AI 用的说明（SKILL.md）
          knot skill install [--dir <目录>]   装到 Claude Code（默认 ~/.claude/skills/knot）
          knot --version

        退出码：0 成功（没变小也算成功），1 有文件失败，2 用法错误
        """)
    }
}

/// knot:// 网址：给命令行、快捷指令、网页链接用。只开放会弹界面、要用户自己操作的动作。
/// 例外是 unattended：只带编号，得有命令行先写好的请求文件才会做（见 UnattendedCapture）
enum KnotURL {
    enum Action: Equatable {
        case hotkey(HotkeyAction)
        case captions
        case convert([URL])
        case scanQR
        case notify(title: String, body: String)
        case unattended(String)
    }

    static func action(_ url: URL) -> Action? {
        guard url.scheme?.lowercased() == "knot", let host = url.host?.lowercased() else { return nil }
        switch host {
        case "capture": return .hotkey(.capture)
        case "record": return .hotkey(.record)
        case "pick-color": return .hotkey(.pickColor)
        case "capture-translate": return .hotkey(.captureTranslate)
        case "translate": return .hotkey(.inputTranslate)
        case "launcher": return .hotkey(.launcher)
        case "captions": return .captions
        case "scan-qr": return .scanQR
        case "unattended":
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value.map { .unattended($0) }
        case "notify":
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let body = q.first(where: { $0.name == "body" })?.value, !body.isEmpty else { return nil }
            let title = q.first(where: { $0.name == "title" })?.value.flatMap { $0.isEmpty ? nil : $0 } ?? "Knot"
            return .notify(title: title, body: body)
        case "convert":
            let files = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "file" }.compactMap(\.value).map { URL(fileURLWithPath: $0) } ?? []
            return .convert(files)
        default: return nil
        }
    }
}
