import Testing
import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
@testable import Knot

/// 新模型的价格：不能落到名字更短的老模型上
struct NewModelPricingTests {
    @Test func opusAndSonnet56() throws {
        let m = 1_000_000
        let u = TokenPricing.Usage(input: m, output: m, write5m: m, write1h: m, read: m)
        let opus = try #require(TokenPricing.cost(u, model: "claude-opus-5-6"))
        #expect(abs(opus - 37.2) < 1e-9)
        let sonnet = try #require(TokenPricing.cost(u, model: "claude-sonnet-5-6"))
        #expect(abs(sonnet - 18.6) < 1e-9)
    }

    /// 没收录的小版本宁可不估价，也不按老型号的价算
    @Test func unknownMinorVersionIsNotGuessed() {
        #expect(TokenPricing.cost(.init(input: 100), model: "claude-opus-5-9") == nil)
        #expect(TokenPricing.cost(.init(input: 100), model: "claude-opus-5-5-20260901") != nil)
        #expect(TokenPricing.cost(.init(input: 100), model: "claude-opus-5-5[1m]") != nil)
    }
}

/// 多音字：系统给的拼音不对时也要搜得到
struct PolyphonicPinyinTests {
    @Test(arguments: [("音乐", "yinyue"), ("音乐", "yy"), ("重启", "chongqi"), ("长截图", "changjietu"), ("长截图", "cjt"),
                      ("番茄钟", "fanqiezhong"), ("银行", "yinhang"), ("音乐", "yinle")])
    func findsByCommonReading(_ name: String, _ query: String) throws {
        let s = try #require(AppEntry.bestScore(query: query, keys: AppEntry.keys(name: name, fileName: name)))
        #expect(s >= 800, "\(name) \(query) \(s)")
    }

    /// 多音字很多时不能把匹配用的字符串撑爆
    @Test func keysStayBounded() {
        #expect(AppEntry.keys(name: "长长长长长长长长乐乐乐乐", fileName: "x").count <= 24)
    }
}

struct CurrencyPhrasingTests {
    @Test func symbolWithTarget() {
        #expect(CurrencyQuery.parse("$100 to cny") == CurrencyQuery(amount: 100, from: "USD", to: "CNY"))
        #expect(CurrencyQuery.parse("$100 in cny") == CurrencyQuery(amount: 100, from: "USD", to: "CNY"))
        #expect(CurrencyQuery.parse("¥100换成美元") == CurrencyQuery(amount: 100, from: "CNY", to: "USD"))
    }

    /// 100 krw 的 k 是货币的开头，不是「千」
    @Test func codesStartingWithK() {
        #expect(CurrencyQuery.parse("100 krw") == CurrencyQuery(amount: 100, from: "KRW", to: nil))
        #expect(CurrencyQuery.parse("1000 krw to usd") == CurrencyQuery(amount: 1000, from: "KRW", to: "USD"))
        #expect(CurrencyQuery.parse("5k krw") == CurrencyQuery(amount: 5000, from: "KRW", to: nil))
        #expect(CurrencyQuery.parse("100 cny to krw") == CurrencyQuery(amount: 100, from: "CNY", to: "KRW"))
    }
}

@MainActor
struct LauncherSelectionTests {
    private func app(_ name: String) -> AppEntry {
        AppEntry(name: name, url: URL(fileURLWithPath: "/Applications/\(name).app"), bundleID: "test.\(name)", keys: AppEntry.keys(name: name, fileName: name))
    }

    /// 已经往下选了，汇率或 App 列表晚到时选中的还是那一项
    @Test func lateDataKeepsSelection() {
        let apps = [app("Safari"), app("Safari Beta"), app("Safari Extra")]
        let vm = LauncherViewModel(apps: apps, usage: UsageStore(defaults: UserDefaults(suiteName: "knot-sel-\(UUID())")!))
        vm.query = "safari"
        vm.move(1)
        let picked = vm.selected?.id
        vm.rates = CurrencyRates(rates: ["USD": 1], updated: Date())
        #expect(vm.selected?.id == picked)
        vm.apps = [app("Safa")] + apps
        #expect(vm.selected?.id == picked)
        vm.query = "safari "
        #expect(vm.selection == 0)
    }
}

@MainActor
struct CaptionPieceTests {
    /// 前面几句定下来后，后面的句子不能多出上一句尾巴上的字
    @Test func noStrayFragments() {
        let m = CaptionsModel()
        let a = "How are you? I am fine! Thanks for asking."
        m.apply("How are you? I am", isFinal: false)
        m.apply("How are you? I am fine! Thanks", isFinal: false)
        m.apply(a, isFinal: true)
        #expect(m.lines.map(\.original) == ["How are you?", "I am fine!", "Thanks for asking."])
    }

    /// 识别器中途改了前面的词（长度变了），不能把半个单词当成新的一句
    @Test func revisedWordLeavesNoHalfWord() {
        let m = CaptionsModel()
        m.apply("Is this the one? And", isFinal: false)
        m.apply("Is this that phone? And then we go.", isFinal: true)
        #expect(m.lines.map(\.original) == ["Is this the one?", "And then we go."])
    }
}

struct MenuBarEdgeTests {
    /// 鼠标顶到屏幕最上沿时 y 等于 maxY，也算在菜单栏里
    @Test func topEdgeCounts() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(MenuBarHider.isInMenuBar(CGPoint(x: 700, y: 982), screen: screen, thickness: 24))
    }
}

struct AnimatedMediaTests {
    private func dir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-anim-\(UUID())")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func solid(_ v: CGFloat, w: Int = 80, h: Int = 60) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()!
    }

    private func brightness(_ img: CGImage) -> Int {
        var px = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(px[0])
    }

    /// 压缩动图：帧数、每帧停多久、循环都要留着
    @Test func compressingGIFKeepsFrames() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let src = d.appendingPathComponent("a.gif")
        let dest = CGImageDestinationCreateWithURL(src as CFURL, UTType.gif.identifier as CFString, 3, nil)!
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for v in [0.0, 0.5, 1.0] {
            CGImageDestinationAddImage(dest, solid(v), [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(dest))
        let out = try MediaConverter.convertImage(src, options: .init(format: nil, quality: 0.8, maxEdge: 40))
        let r = try #require(CGImageSourceCreateWithURL(out as CFURL, nil))
        #expect(CGImageSourceGetCount(r) == 3)
        let p = CGImageSourceCopyPropertiesAtIndex(r, 2, nil) as? [CFString: Any]
        let gif = p?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = gif?[kCGImagePropertyGIFDelayTime] as? Double
        #expect(delay == 0.2)
        let width = p?[kCGImagePropertyPixelWidth] as? Int
        #expect(width == 40)
        let last = try #require(CGImageSourceCreateImageAtIndex(r, 2, nil))
        #expect(brightness(last) > 230)
    }

    /// 录屏的画面不变时好几秒才有一帧：转 GIF 时新画面不能提前出现
    @Test func gifFollowsSparseFrames() async throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let url = d.appendingPathComponent("sparse.mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 120])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 120])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for (t, v) in [(0.0, Int32(10)), (1.5, Int32(245))] {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            memset(CVPixelBufferGetBaseAddress(pb!), v, CVPixelBufferGetDataSize(pb!))
            CVPixelBufferUnlockBaseAddress(pb!, [])
            ad.append(pb!, withPresentationTime: CMTime(seconds: t, preferredTimescale: 600))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: 2, preferredTimescale: 600))
        await writer.finishWriting()
        let gif = try await MediaConverter.makeGIF(url, options: .init(fps: 10, maxEdge: 160))
        let r = try #require(CGImageSourceCreateWithURL(gif as CFURL, nil))
        #expect(CGImageSourceGetCount(r) == 20)
        let levels = (0..<CGImageSourceGetCount(r)).map { brightness(CGImageSourceCreateImageAtIndex(r, $0, nil)!) }
        #expect(levels[0..<14].allSatisfy { $0 < 60 }, "\(levels)")
        #expect(levels[16...].allSatisfy { $0 > 190 }, "\(levels)")
    }
}

/// 换了价格表：旧存档的金额要按新价重算；记录文件已经删掉的那几天保留旧数
struct LedgerRepricingTests {
    @Test func repricesOnceAndKeepsDeletedDays() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("knot-reprice-\(UUID())")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = ISO8601DateFormatter().date(from: "2026-12-22T12:00:00Z")!
        let log = d.appendingPathComponent("a.jsonl"), store = d.appendingPathComponent("usage.json")
        try (#"{"type":"assistant","timestamp":"2026-12-22T08:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":1000000,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}"# + "\n")
            .write(to: log, atomically: true, encoding: .utf8)
        let old = #"{"version":1,"files":{"\#(log.path)":{"offset":\#(try Data(contentsOf: log).count),"codexLast":0,"codexParts":[0,0,0,0]}},"seen":{},"days":{"2026-12-22":{"claude":{"tokens":1000000,"week":0,"messages":1,"cost":5,"unpriced":0,"models":{"claude-opus-5-6":{"tokens":1000000,"messages":1,"cost":5}}},"codex":{"tokens":0,"week":0,"messages":0,"cost":0,"unpriced":0,"models":{}}},"2026-12-20":{"claude":{"tokens":77,"week":0,"messages":1,"cost":3,"unpriced":0,"models":{}},"codex":{"tokens":0,"week":0,"messages":0,"cost":0,"unpriced":0,"models":{}}}}}"#
        try old.write(to: store, atomically: true, encoding: .utf8)
        let first = TodayTokenCounter(store: store).count(claude: [log], codex: [], now: now, calendar: cal)
        #expect(first["Claude"]?.cost == 4)
        #expect(first["Claude"]?.week == 1_000_077)
        let again = TodayTokenCounter(store: store).count(claude: [log], codex: [], now: now, calendar: cal)
        #expect(again["Claude"]?.cost == 4 && again["Claude"]?.week == 1_000_077)
    }
}
