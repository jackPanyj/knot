import Testing
import AppKit
@testable import Knot

struct CalculatorDetailTests {
    @Test func thousandsSeparators() {
        #expect(Calculator.evaluate("1,234*2") == 2468)
        #expect(Calculator.evaluate("1,234,567+1") == 1_234_568)
        #expect(Calculator.evaluate("1,2*3") == nil)
    }

    /// 负号比乘方后算（和数学写法一致）；指数可以是负的
    @Test func minusAndPower() {
        #expect(Calculator.evaluate("-2^2") == -4)
        #expect(Calculator.evaluate("(-2)^2") == 4)
        #expect(Calculator.evaluate("2^-2") == 0.25)
        #expect(Calculator.evaluate("2*-3") == -6)
    }

    @Test func tinyResultIsNotZero() {
        #expect(Calculator.format(1e-15) != "0")
        #expect(Calculator.format(0) == "0")
        #expect(Calculator.format(0.1 + 0.2) == "0.3")
    }
}

struct ClipboardDetailTests {
    private func dir() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("knot-small-\(UUID())") }

    /// 同样的字换了格式再复制：粘贴出来要是新的格式
    @Test func recopyUpdatesFormatting() throws {
        let d = dir(); defer { try? FileManager.default.removeItem(at: d) }
        let store = try ClipboardStore(directory: d)
        func snap(_ rtf: String) -> PasteboardSnapshot { .init(types: [], string: "hello", rtf: Data(rtf.utf8), png: nil, fileURLs: [], sourceBundleID: nil) }
        _ = try store.add(snap("old"))
        let item = try #require(try store.add(snap("new")))
        #expect(try Data(contentsOf: URL(fileURLWithPath: #require(item.payloadPath))) == Data("new".utf8))
    }

    /// 验证码标成「别记录」，其他剪贴板工具也不会存下来
    @MainActor @Test func codesAreConcealed() {
        let pb = NSPasteboard(name: .init("knot-test-\(UUID())"))
        defer { pb.releaseGlobally() }
        pb.copySecret("123456")
        #expect(pb.string(forType: .string) == "123456")
        #expect(!ClipboardFilter.shouldRecord(ClipboardMonitor.snapshot(pb), excluded: []))
        #expect(pb.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
    }
}

struct CLIDetailTests {
    private func dir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-cli-\(UUID())")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// -o 覆盖已有文件：挪不过去时原来的文件要还在
    @Test func failedMoveKeepsTarget() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let target = d.appendingPathComponent("a.jpg")
        try Data("old".utf8).write(to: target)
        #expect(throws: (any Error).self) { try KnotCLI.move(d.appendingPathComponent("missing.jpg"), to: target, input: target) }
        #expect(try Data(contentsOf: target) == Data("old".utf8))
        let fresh = d.appendingPathComponent("b.jpg")
        try Data("new".utf8).write(to: fresh)
        #expect(try KnotCLI.move(fresh, to: target, input: target).lastPathComponent == "a.jpg")
        #expect(try Data(contentsOf: target) == Data("new".utf8))
        #expect(!FileManager.default.fileExists(atPath: fresh.path))
    }

    /// 已经有别的软件叫 knot：不覆盖它
    @Test func installerKeepsForeignCommand() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let other = d.appendingPathComponent("knot")
        try Data("#!/bin/sh\necho other\n".utf8).write(to: other)
        #expect(CLIInstaller.install(executable: URL(fileURLWithPath: "/x/Knot"), candidates: [d]) == nil)
        #expect(try String(contentsOf: other, encoding: .utf8).contains("other"))
    }

    /// 原文走标准输入，不出现在进程参数里（别的程序看得到进程参数）
    @Test func promptGoesThroughStdin() async throws {
        #expect(!ClaudeCLIEngine.arguments(model: "haiku", system: "S").contains("secret"))
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let script = d.appendingPathComponent("fake.sh")
        try "#!/bin/sh\nread line\nprintf '{\"type\":\"result\",\"is_error\":false,\"result\":\"%s\"}\\n' \"$line\"\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        var last = ""
        for try await s in ClaudeCLIEngine(binaryPath: script.path, model: "haiku").complete(system: "S", text: "--secret text") { last = s }
        #expect(last == "--secret text")
    }
}

struct AppIndexDetailTests {
    /// 两个不同的 App 用了同一个 bundle ID（同一软件的两个版本）：都要能搜到；同名的副本只留一个
    @Test func sameBundleIDDifferentNames() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-apps-\(UUID())")
        defer { try? FileManager.default.removeItem(at: d) }
        func make(_ folder: String, _ name: String) throws {
            let c = d.appendingPathComponent("\(folder)/\(name).app/Contents")
            try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
            let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.knot.same", "CFBundlePackageType": "APPL"], format: .xml, options: 0)
            try plist.write(to: c.appendingPathComponent("Info.plist"))
        }
        try make("a", "Foo"); try make("a", "Foo Beta"); try make("b", "Foo")
        let names = AppIndex.scan(directories: ["a", "b"].map { d.appendingPathComponent($0).path }).filter { $0.bundleID == "test.knot.same" }.map(\.name)
        #expect(names.sorted() == ["Foo", "Foo Beta"])
    }
}

struct WidgetDetailTests {
    /// 英文界面用 K / M / B，不能出现「亿」，也不能把 1 亿写成 1B
    @Test func englishNumbers() {
        #expect(AIQuota.compact(230_000_000, chinese: false) == "230M")
        #expect(AIQuota.compact(7_460_000_000, chinese: false) == "7.5B")
        #expect(AIQuota.compact(12_300, chinese: false) == "12.3K")
        #expect(AIQuota.compact(999, chinese: false) == "999")
        #expect(Formatters.tokens(150_000_000, chinese: false) == "150M")
        #expect(Formatters.tokens(150_000_000, chinese: true) == "1.5 亿")
    }

    /// 有负数的走势图：范围要包住负数
    @Test func chartsIncludeNegatives() throws {
        let r = try #require(ChartScale.domain([-5, 3, 1]))
        #expect(r.lowerBound <= -5 && r.upperBound >= 3)
        let all = try #require(ChartScale.domain([-5, -3]))
        #expect(all.lowerBound <= -5 && all.upperBound >= 0)
        #expect(ChartScale.domain([0, 3]) == nil)
    }

    /// 系统用佛历这类历法时，年份不能算错
    @Test func holidaysUnderOtherCalendars() throws {
        var buddhist = Calendar(identifier: .buddhist); buddhist.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        var greg = Calendar(identifier: .gregorian); greg.timeZone = buddhist.timeZone
        let ics = "BEGIN:VEVENT\nDTSTART;VALUE=DATE:20270101\nSUMMARY:元旦（休）\nX-APPLE-SPECIAL-DAY:WORK-HOLIDAY\nEND:VEVENT"
        let e = try #require(Holidays.parse(ics, calendar: buddhist).first)
        #expect(e.start == greg.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        #expect(AIQuota.codexDayPath(e.start, timeZone: greg.timeZone) == "2027/01/01")
    }

    /// 半夜跨天完成的番茄：通知里不能写「第 0 个」
    @Test @MainActor func pomodoroAcrossMidnight() {
        let p = Pomodoro(defaults: UserDefaults(suiteName: "knot-midnight-\(UUID())")!)
        defer { p.stop() }
        let start = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 23, minute: 34, second: 59))!
        var title = ""
        p.onPhaseEnd = { title = p.endMessage($0).title }
        p.start(now: start)
        p.tick(now: start.addingTimeInterval(25 * 60 + 30))
        #expect(title.contains("1"), "\(title)")
    }

    @Test func magnifierNearEdges() {
        // 鼠标在左下角：裁出来的图少了左边 7 列、下边 7 行，要画在框里对应的位置
        let r = OverlayView.magnifiedRect(crop: CGRect(x: 0, y: 92, width: 8, height: 8), src: CGRect(x: -7, y: 92, width: 15, height: 15),
                                          box: CGRect(x: 100, y: 200, width: 120, height: 120), zoom: 8)
        #expect(r == CGRect(x: 156, y: 256, width: 64, height: 64))
    }
}

struct AppDetailTests {
    /// 崩溃报告里的路径斜杠是转义过的，用户名也要去掉
    @Test func anonymizesEscapedPaths() {
        let t = FeedbackBundle.anonymize(#"{"a":"\/Users\/someone\/x","b":"/Users/someone/y"}"#, home: "/Users/someone")
        #expect(!t.contains("someone"))
    }

    @Test func rejectsBadDownload() {
        let url = URL(string: "https://example.com/Knot.dmg")!
        func r(_ code: Int) -> HTTPURLResponse { HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)! }
        #expect(UpdateChecker.isGoodDownload(r(200), bytes: 3_000_000))
        #expect(!UpdateChecker.isGoodDownload(r(404), bytes: 3_000_000))
        #expect(!UpdateChecker.isGoodDownload(r(200), bytes: 900))
    }

    /// 从问 AI 页退回首页：留着的字要有搜索结果，不能是空白页
    @MainActor @Test func leavingAIShowsResults() {
        let vm = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-ai-\(UUID())")!))
        vm.route = .ai(question: "q")
        vm.query = "draft"
        #expect(vm.items.isEmpty)
        vm.route = .home
        #expect(!vm.items.isEmpty)
    }

    /// 扫到两步验证二维码：文字框里不能出现带密钥的原文
    @Test func scannedSecretStaysHidden() {
        let otp = "otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP"
        #expect(CodeFinder.visibleText(codes: [otp, "https://example.com"]) == "https://example.com")
    }

    @Test func tinyClipboardImageFailureIsReported() async {
        let c = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let img = c.makeImage()!
        let fails = (try? await TextRecognizer.recognize(img)) == nil
        var errors: [String] = []
        let code = await KnotCLI.run(["ocr"], cwd: URL(fileURLWithPath: "/"), clipboard: { img }, out: { _ in }, err: { errors.append($0) }, open: { _ in true })
        #expect(code == (fails ? 1 : 0) && errors.isEmpty != fails, "fails=\(fails)")
    }
}
