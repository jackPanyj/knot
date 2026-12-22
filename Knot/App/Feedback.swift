import AppKit

/// 系统给 Knot 存的崩溃报告：~/Library/Logs/DiagnosticReports/Knot-*.ips
enum CrashReports {
    struct Report: Equatable { let url: URL; let date: Date }

    static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")

    static func list(in dir: URL = directory) -> [Report] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls
            .filter { $0.lastPathComponent.hasPrefix("Knot-") && $0.pathExtension == "ips" && !isTestRun($0) }
            .map { Report(url: $0, date: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.date > $1.date }
    }

    /// 测试进程崩溃（测试宿主就是 Knot.app，系统也记成 Knot-*.ips）：加载了 XCTest 框架
    private static func isTestRun(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        return data.range(of: Data("XCTestCore".utf8)) != nil
    }

    static func newer(than date: Date, in dir: URL = directory) -> [Report] { list(in: dir).filter { $0.date > date } }

    /// 第一次（还没记过）不弹，只记下最新那份；之后出现更新的崩溃报告才弹
    static func shouldPrompt(lastSeen: Date?, newest: Date?) -> Bool {
        guard let lastSeen, let newest else { return false }
        return newest > lastSeen
    }
}

/// 打包反馈：说明.txt（描述 + 系统信息）、日志、最近 3 份崩溃报告，压成 zip。路径里的用户名换成 ~
enum FeedbackBundle {
    static let repo = "jackPanyj/knot"

    static func systemInfo() -> String {
        let b = Bundle.main
        let version = b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = b.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let mem = ProcessInfo.processInfo.physicalMemory / 1_073_741_824
        return """
        Knot \(version) (\(build))
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        机型 \(sysctl("hw.model")) · \(sysctl("machdep.cpu.brand_string")) · 内存 \(mem) GB
        语言 \(Locale.preferredLanguages.first ?? "?")
        Knot 内存 \(MemoryStats.current().now) MB（峰值 \(MemoryStats.current().peak) MB）
        """
    }

    private static func sysctl(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "?" }
        return String(cString: buf)
    }

    static func make(note: String, includeLogs: Bool, logDir: URL = AppLog.shared.directory, crashDir: URL = CrashReports.directory,
                     outputDir: URL, home: String = NSHomeDirectory(), now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = "Knot 反馈 \(f.string(from: now))"
        // zip 里面的文件名用英文：Windows、手机解压中文名常乱码（外面的 zip 文件名可以是中文）
        let inner = "knot-feedback-" + f.string(from: now).replacingOccurrences(of: " ", with: "_")
        let stage = fm.temporaryDirectory.appendingPathComponent("knot-feedback-\(UUID().uuidString)").appendingPathComponent(inner)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage.deletingLastPathComponent()) }

        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let info = (trimmed.isEmpty ? "" : "问题描述：\n\(trimmed)\n\n") + systemInfo() + "\n"
        try info.write(to: stage.appendingPathComponent("info.txt"), atomically: true, encoding: .utf8)

        if includeLogs {
            func copyAnonymized(_ src: URL) {
                guard let data = try? Data(contentsOf: src) else { return }
                let text = anonymize(String(decoding: data, as: UTF8.self), home: home)
                try? text.write(to: stage.appendingPathComponent(src.lastPathComponent), atomically: true, encoding: .utf8)
            }
            for n in ["knot.log", "knot.1.log"] where fm.fileExists(atPath: logDir.appendingPathComponent(n).path) {
                copyAnonymized(logDir.appendingPathComponent(n))
            }
            for r in CrashReports.list(in: crashDir).prefix(3) { copyAnonymized(r.url) }
        }

        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        var zip = outputDir.appendingPathComponent(name + ".zip")
        var n = 2
        while fm.fileExists(atPath: zip.path) { zip = outputDir.appendingPathComponent("\(name) \(n).zip"); n += 1 }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--keepParent", stage.path, zip.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return zip
    }

    /// 去掉家目录（里面有用户名）；崩溃报告是 JSON，斜杠写成 \/
    static func anonymize(_ text: String, home: String) -> String {
        text.replacingOccurrences(of: home, with: "~").replacingOccurrences(of: home.replacingOccurrences(of: "/", with: "\\/"), with: "~")
    }

    /// GitHub 新建 issue 的链接：标题取描述第一行，正文是描述 + 系统信息（日志太大放不进链接，让用户把 zip 拖进去）
    static func issueURL(note: String, info: String) -> URL {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = trimmed.split(separator: "\n").first.map(String.init) ?? ""
        let title = first.isEmpty ? String(localized: "问题反馈") : String(first.prefix(60))
        var body = (trimmed.isEmpty ? "" : trimmed + "\n\n") + "---\n" + info + "\n\n" + String(localized: "（可以把桌面上的「Knot 反馈」zip 拖到这里）")
        // 链接太长浏览器 / GitHub 会拒：按编码后的长度截（中文一个字编码后 9 个字符）
        var c = URLComponents(string: "https://github.com/\(repo)/issues/new")!
        while true {
            c.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body)]
            if c.url!.absoluteString.count < 7000 || body.count < 20 { return c.url! }
            body = String(body.prefix(body.count * 8 / 10)) + "…"
        }
    }
}

/// 反馈的界面：菜单里的「反馈问题…」，以及崩溃后下次启动的提示
@MainActor
enum FeedbackController {
    static func show(crashed: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = crashed ? String(localized: "Knot 上次意外退出了") : String(localized: "反馈问题")
        a.informativeText = String(localized: "会在桌面生成一个反馈文件（zip），并复制到剪贴板，你可以直接粘贴发给开发者。")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 110))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 26, width: 320, height: 84))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = NSTextView(frame: scroll.bounds)
        text.isRichText = false
        text.font = .systemFont(ofSize: 13)
        text.autoresizingMask = [.width]
        scroll.documentView = text
        let check = NSButton(checkboxWithTitle: String(localized: "附上日志和崩溃报告（不含剪贴板和你输入的文字）"), target: nil, action: nil)
        check.state = .on
        check.frame = NSRect(x: 0, y: 0, width: 320, height: 20)
        box.addSubview(scroll)
        box.addSubview(check)
        a.accessoryView = box
        a.window.initialFirstResponder = text
        a.addButton(withTitle: String(localized: "生成反馈文件"))
        a.addButton(withTitle: crashed ? String(localized: "不用了") : String(localized: "取消"))
        guard a.runModal() == .alertFirstButtonReturn else { return }

        let note = text.string
        AppLog.shared.flush()
        do {
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
            let zip = try FeedbackBundle.make(note: note, includeLogs: check.state == .on, outputDir: desktop)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([zip as NSURL])
            NSWorkspace.shared.activateFileViewerSelecting([zip])
            let done = NSAlert()
            done.messageText = String(localized: "反馈文件已放到桌面，也复制到了剪贴板")
            done.informativeText = String(localized: "可以直接粘贴到微信、Telegram 发给开发者；也可以在 GitHub 上提问题，把这个文件拖进去。")
            done.addButton(withTitle: String(localized: "好"))
            done.addButton(withTitle: String(localized: "在 GitHub 提问题"))
            if done.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.open(FeedbackBundle.issueURL(note: note, info: FeedbackBundle.systemInfo()))
            }
        } catch {
            knotLog("feedback bundle failed: \(error)", level: "error")
            let e = NSAlert()
            e.messageText = String(localized: "生成反馈文件失败")
            e.informativeText = error.localizedDescription
            e.runModal()
        }
    }

    /// 启动时看看上次有没有崩溃：有新的崩溃报告就过几秒问一下要不要反馈
    static func checkCrashOnLaunch(settings: AppSettings) {
        let newest = CrashReports.list().first?.date
        let prompt = CrashReports.shouldPrompt(lastSeen: settings.lastCrashSeen, newest: newest)
        settings.lastCrashSeen = newest ?? settings.lastCrashSeen ?? Date()
        guard prompt else { return }
        knotLog("found crash report from last run", level: "warn")
        Task {
            try? await Task.sleep(for: .seconds(3))
            await ModalAlert.run { show(crashed: true) }
        }
    }
}
