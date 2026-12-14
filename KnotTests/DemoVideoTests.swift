import Testing
import SwiftUI
import AppKit
@testable import Knot

/// 生成 README 介绍视频的画面：用 Knot 真实的界面 + 示例数据，离屏渲染成一张张 PNG。
/// 平时跳过；scripts/make-demo.sh 会带上 KNOT_DEMO=1 跑它，再用 ffmpeg 拼成 mp4 / GIF。
@MainActor
struct DemoVideoTests {
    static let out = ProcessInfo.processInfo.environment["KNOT_DEMO_OUT"] ?? NSTemporaryDirectory() + "knot-demo"
    static let canvas = CGSize(width: 1280, height: 800)
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private var list: [(String, Double)] = []
    private var n = 0

    @Test(.enabled(if: ProcessInfo.processInfo.environment["KNOT_DEMO"] == "1"))
    mutating func renderDemo() async throws {
        try? FileManager.default.removeItem(atPath: Self.out)
        try FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
        UIScale.factor = 1.3
        let st = AppSettings(defaults: UserDefaults(suiteName: "knot-demo-\(UUID())")!)
        let lw = 750 * UIScale.factor, lh = 474 * UIScale.factor

        // 1. 片头
        try shot(Title(), 3)

        // 2. 启动器首页 + 小组件
        let store = try await makeStore(st)
        let model = LauncherViewModel(apps: [], usage: UsageStore(defaults: UserDefaults(suiteName: "knot-demo-u-\(UUID())")!))
        var keys: [String: String] = [:]
        for c in ToolCommands.all {
            if let k = c.id == "settings" ? "⌘," : HotkeyAction(rawValue: c.id).flatMap({ st.hotkeys[$0]?.display }) { keys[c.id] = k }
        }
        model.commandHotkeys = keys
        let launcher = { LauncherView(model: model, onCommand: { _ in false }, activate: { _ in },
                                      home: { WidgetHome(store: store, open: { _ in }) },
                                      detail: { _, _ in EmptyView() }, material: false)
            .frame(width: lw, height: lh).background(Color(white: 0.11)).environment(\.colorScheme, .dark) }
        try shot(Scene(zh: "⌥Space 打开启动器", en: "Press ⌥Space — apps, commands and widgets in one place") { launcher() }, 3.2)

        // 3. 搜命令（显示快捷键）
        for (q, d) in [("截", 0.5), ("截图", 2.6)] {
            model.query = q
            try shot(Scene(zh: "搜应用、命令，带拼音和快捷键", en: "Search apps and commands (pinyin works too)") { launcher() }, d)
        }

        // 4. 问 AI：输入问题按 Tab
        model.query = ""
        let question = "用一句话解释 TCP 三次握手"
        let answer = "客户端发 SYN 请求连接，服务器回 SYN+ACK 表示同意，客户端再回 ACK 确认——三步之后双方都确认了对方能收能发，连接建立。"
        model.route = .ai(question: question)
        let steps = [0.18, 0.45, 0.75, 1.0]
        for (i, f) in steps.enumerated() {
            var ai = QuickAIState()
            ai.modelTitle = "Claude"
            ai.turns = [.init(question: question, answer: String(answer.prefix(Int(Double(answer.count) * f))), state: i == steps.count - 1 ? .done : .loading)]
            model.ai = ai
            try shot(Scene(zh: "按 Tab 直接问 AI，可以连续追问", en: "Hit Tab to ask AI, with follow-ups") { launcher() }, i == steps.count - 1 ? 2.4 : 0.45)
        }

        // 5. 翻译
        let tvm = TranslationViewModel(engines: [])
        tvm.source = "Knot keeps your launcher, screenshots, recording, translation and clipboard in one tiny native app."
        tvm.results = [
            ServiceResult(id: UUID(), name: "系统翻译", text: "Knot 把启动器、截图、录屏、翻译和剪贴板都放进一个小巧的原生 App。", state: .done, kind: .apple),
            ServiceResult(id: UUID(), name: "Google", text: "Knot 将你的启动器、截图、屏幕录制、翻译和剪贴板集中在一个小巧的原生应用中。", state: .done, kind: .google),
            ServiceResult(id: UUID(), name: "Claude", text: "Knot 用一个轻巧的原生应用，装下了启动器、截图、录屏、翻译和剪贴板。", state: .done, kind: .ai, providerKind: .claudeSubscription),
        ]
        try shot(Scene(zh: "划词 / 截图 / 输入翻译，多个服务对照", en: "Translate selected text, screenshots or input — compare services") {
            TranslationPanelView(model: tvm, close: {}, material: false).frame(width: 520, height: 520)
                .background(Color(white: 0.11)).environment(\.colorScheme, .dark)
        }, 3.2)

        // 6. 剪贴板历史
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("knot-demo-clip-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let clip = try ClipboardStore(directory: dir)
        let now = Date()
        for (i, t) in ["#FF6A3D", "git switch -c feature/long-screenshot origin/main",
                       "https://github.com/jackPanyj/knot", "会议纪要：下周二前完成 0.2.0 发布，README 改成中英双语。",
                       "SELECT name, count(*) FROM events GROUP BY name ORDER BY 2 DESC LIMIT 20;"].enumerated() {
            _ = try clip.add(PasteboardSnapshot(types: [], string: t, rtf: nil, png: nil, fileURLs: [], sourceBundleID: nil),
                             now: now.addingTimeInterval(Double(-(5 - i) * 140)))
        }
        let cvm = ClipboardPanelModel(store: clip)
        cvm.query = ""   // 触发读取
        cvm.selectedID = cvm.items.first?.id
        try shot(Scene(zh: "⌥V 剪贴板历史：搜索、粘贴、贴到屏幕", en: "⌥V clipboard history — search, paste, pin to screen") {
            ClipboardPanelView(model: cvm).frame(width: 720, height: 440).background(Color(white: 0.11)).environment(\.colorScheme, .dark)
        }, 3.2)

        // 7. 截图背景美化
        let renderer = ImageRenderer(content: SampleShot())
        renderer.scale = 2
        let sample = renderer.cgImage!
        let bm = BeautifyModel(source: sample, scale: 2, settings: st)
        try shot(Scene(zh: "截图：标注、长截图、背景美化", en: "Screenshots — annotate, scrolling capture, beautify") {
            BeautifyView(model: bm, copy: {}, save: {}, pin: {}).frame(width: 700, height: 520)
                .background(Color(white: 0.16)).environment(\.colorScheme, .dark)
        }, 3.2)

        // 8. 贴到屏幕 / 钉图
        let color = ClipboardPin.renderColor(RGBA(hex: 0xFF6A3D), label: "#FF6A3D", scale: 2)
        let text = ClipboardPin.renderText("curl -s https://api.example.com/v1/orders?limit=20\n返回 200：{\"orders\": [], \"next\": null}", scale: 2)
        try shot(Scene(zh: "⌃⌘V 把剪贴板贴到屏幕，钉住对照", en: "⌃⌘V pins your clipboard on screen — images, text, colors") {
            ZStack(alignment: .topLeading) {
                SampleEditor().frame(width: 860, height: 520)
                Image(decorative: color, scale: 2).shadow(color: .black.opacity(0.35), radius: 14, y: 6).offset(x: 610, y: 40)
                Image(decorative: text, scale: 2).shadow(color: .black.opacity(0.35), radius: 14, y: 6).offset(x: 360, y: 330)
            }.frame(width: 860, height: 520)
        }, 3.2)

        // 9. 片尾
        try shot(Ending(), 3)

        let txt = list.map { "file '\($0.0)'\nduration \($0.1)" }.joined(separator: "\n") + "\nfile '\(list.last!.0)'\n"
        try txt.write(toFile: Self.out + "/frames.txt", atomically: true, encoding: .utf8)
    }

    private func makeStore(_ st: AppSettings) async throws -> WidgetDataStore {
        let examples = Self.repo.appendingPathComponent("examples/widgets")
        // 日程按现在往后排，录的时候都还没过
        let t0 = Calendar.current.date(bySetting: .minute, value: 0, of: Date().addingTimeInterval(3600)) ?? Date()
        let events = [CalEvent(title: "产品评审", start: t0, end: t0.addingTimeInterval(3600), allDay: false, calendar: "Work", color: "#5B8DEF"),
                      CalEvent(title: "1:1 周会", start: t0.addingTimeInterval(5400), end: t0.addingTimeInterval(7200), allDay: false, calendar: "Work", color: "#5B8DEF"),
                      CalEvent(title: "健身", start: t0.addingTimeInterval(10800), end: t0.addingTimeInterval(14400), allDay: false, calendar: "Home", color: "#3DBE7A")]
        let store = WidgetDataStore(folder: examples, runner: { try await PluginRunner.run($0) }, cacheURL: nil, builtinLoader: { kind, _ in
            kind == .calendar ? CalendarWidget.output(events: events, now: Date()) : try await WidgetDataStore.loadBuiltin(kind, config: "Tokyo")
        })
        let names = ["30-btc.10m.py", "20-time-progress.1h.py"]
        st.knownPlugins = names
        st.widgetLayout = [BuiltinWidget.system.id, BuiltinWidget.weather.id, BuiltinWidget.calendar.id] + names
        st.setWidgetSize(.medium, for: BuiltinWidget.system.id)
        st.setWidgetSize(.small, for: BuiltinWidget.weather.id)
        st.setWidgetSize(.small, for: BuiltinWidget.calendar.id)
        for n in names { st.setWidgetSize(.medium, for: n) }
        store.settings = st
        store.appear()
        store.refreshPlugins(now: Date())
        for _ in 0..<150 {
            let ids = st.widgetLayout!.dropFirst()
            if ids.allSatisfy({ store.plugin($0)?.output != nil }) && store.system != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .seconds(4))   // CPU 走势攒几个点
        return store
    }

    private mutating func shot(_ view: some View, _ seconds: Double) throws {
        n += 1
        let name = String(format: "f%03d.png", n)
        let host = NSHostingView(rootView: view.frame(width: Self.canvas.width, height: Self.canvas.height))
        host.frame = CGRect(origin: .zero, size: Self.canvas)
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: Self.out + "/" + name))
        list.append((name, seconds))
    }
}

private let bg = LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.17), Color(red: 0.17, green: 0.21, blue: 0.30)],
                                startPoint: .topLeading, endPoint: .bottomTrailing)

private struct Scene<C: View>: View {
    let zh: String, en: String
    @ViewBuilder var content: () -> C
    var body: some View {
        ZStack {
            bg
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Text(zh).font(.system(size: 32, weight: .bold)).foregroundStyle(.white)
                    Text(en).font(.system(size: 17)).foregroundStyle(.white.opacity(0.65))
                }.padding(.top, 34)
                content().clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct Title: View {
    var body: some View {
        ZStack {
            bg
            VStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().frame(width: 150, height: 150)
                Text("Knot").font(.system(size: 64, weight: .bold)).foregroundStyle(.white)
                Text("启动器 · 截图 · 录屏 · 翻译 · 剪贴板 · AI").font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                Text("One tiny native Mac app instead of five").font(.system(size: 19)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

private struct Ending: View {
    var body: some View {
        ZStack {
            bg
            VStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().frame(width: 96, height: 96)
                Text("github.com/jackPanyj/knot").font(.system(size: 34, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
                Text("开源 · 约 11 MB · macOS 26+").font(.system(size: 20)).foregroundStyle(.white.opacity(0.8))
                Text("Open source · ~11 MB · macOS 26+").font(.system(size: 17)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// 背景美化用的示例截图
private struct SampleShot: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 10, height: 10) } }
            Text("release.sh").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
            Group {
                Text("$ scripts/release.sh 0.2.0").foregroundStyle(.white)
                Text("▸ 版本 0.1.0 → 0.2.0，跑测试…").foregroundStyle(.white.opacity(0.75))
                Text("▸ 打 DMG…").foregroundStyle(.white.opacity(0.75))
                Text("▸ 推到 GitHub…").foregroundStyle(.white.opacity(0.75))
                Text("✓ 已发布 v0.2.0").foregroundStyle(Color(red: 0.4, green: 0.85, blue: 0.5))
            }.font(.system(size: 14, design: .monospaced))
        }
        .padding(18).frame(width: 420, alignment: .leading)
        .background(Color(red: 0.11, green: 0.12, blue: 0.14))
    }
}

/// 贴图场景的背景：一个假的编辑器窗口
private struct SampleEditor: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.12, green: 0.13, blue: 0.16)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(0..<18, id: \.self) { i in
                    HStack(spacing: 8) {
                        Text("\(i + 1)").font(.system(size: 12, design: .monospaced)).foregroundStyle(.white.opacity(0.25)).frame(width: 22, alignment: .trailing)
                        RoundedRectangle(cornerRadius: 3).fill([Color.purple, .blue, .teal, .orange, .gray][i % 5].opacity(0.55))
                            .frame(width: CGFloat(60 + (i * 53) % 320), height: 10)
                        RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.25)).frame(width: CGFloat(40 + (i * 37) % 200), height: 10)
                    }
                }
            }.padding(22)
        }
    }
}
