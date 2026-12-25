import AppKit
import SwiftUI

/// 启动器的搜索框：方向键、回车、esc 走 NSTextField 的命令（输入法拼字时不会收到）
struct LauncherSearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder = String(localized: "搜索 App，输入算式，或要翻译的文字")
    var onCommand: (Selector) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: UIScale.s(20))
        f.placeholderString = placeholder
        f.delegate = context.coordinator
        f.cell?.usesSingleLineMode = true
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }
        if f.placeholderString != placeholder { f.placeholderString = placeholder }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: LauncherSearchField
        init(_ p: LauncherSearchField) { parent = p }
        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField else { return }
            parent.text = f.stringValue
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            parent.onCommand(sel)
        }
    }
}

/// 毛玻璃背景
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// 深色毛玻璃：毛玻璃上再叠一层深色。只有毛玻璃的话，背后是白色网页时整块会发灰、白字看不清（同 Raycast 的做法）
struct FrostedBackground: View {
    nonisolated static let tintWhite = 0.08
    nonisolated static let tintOpacity = 0.6

    var body: some View {
        ZStack {
            VisualEffectBackground()
            Color(white: Self.tintWhite).opacity(Self.tintOpacity)
        }
    }
}

/// 按键提示：↩、esc、⌘1 之类
/// 鼠标停 0.3 秒就在上方冒出的小提示（系统的 .help 要等 1～2 秒）
struct HoverTip: ViewModifier {
    let text: String
    var delay: Duration = .milliseconds(300)
    @State var shown = false
    @State private var pending: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                pending?.cancel()
                if inside {
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: delay)
                        if !Task.isCancelled { withAnimation(.easeOut(duration: 0.12)) { shown = true } }
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.08)) { shown = false }
                }
            }
            .overlay(alignment: .bottomLeading) {
                if shown {
                    Text(text)
                        .font(.ks(size: 11)).foregroundStyle(.primary)
                        .fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.18)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                        .offset(y: -UIScale.s(24))
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .zIndex(shown ? 1 : 0)
    }
}

extension View {
    func hoverTip(_ text: String) -> some View { modifier(HoverTip(text: text)) }
}

struct KeyCap: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.ks(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5).frame(minWidth: UIScale.s(20), minHeight: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.1)))
    }
}

/// 照 Raycast 的样子：上面搜索框，中间内容，下面一条操作栏
struct LauncherView<Home: View, Detail: View>: View {
    @ObservedObject var model: LauncherViewModel
    var onCommand: (Selector) -> Bool
    var activate: (LauncherItem) -> Void
    @ViewBuilder var home: () -> Home
    @ViewBuilder var detail: (LauncherRoute, Binding<Int>) -> Detail
    /// 离屏渲染检查时关掉毛玻璃（NSVisualEffectView 渲染不出来）
    var material = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: UIScale.s(1))
            Group {
                if case .ai = model.route {
                    QuickAIAnswerView(ai: model.ai)
                } else if model.route != .home {
                    detail(model.route, $model.detailIndex)
                } else if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    home()
                } else {
                    results
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .background { if material { FrostedBackground() } else { Color(white: 0.13) } }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }

    private var isAI: Bool { if case .ai = model.route { true } else { false } }

    private var header: some View {
        HStack(spacing: 10) {
            if model.route != .home {
                Button { model.query = ""; model.route = .home } label: {
                    Image(systemName: "chevron.left").font(.ks(size: 12, weight: .semibold))
                        .frame(width: UIScale.s(26), height: UIScale.s(26))
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.1)))
                }
                .buttonStyle(.plain).help("返回（esc）")
                if !isAI { Text(model.route.title).font(.ks(size: 15, weight: .medium)) }
            }
            LauncherSearchField(text: $model.query, placeholder: isAI ? (model.ai.isLoading ? String(localized: "回答中…") : String(localized: "继续追问…")) : String(localized: "搜索 App，输入算式，或要翻译的文字"),
                                onCommand: onCommand)
                .opacity(model.route == .home || isAI ? 1 : 0.0001)
        }
        .padding(.horizontal, 18).frame(height: UIScale.s(56))
    }

    // MARK: 搜索结果

    private struct Section: Identifiable {
        var title: String
        var rows: [(index: Int, item: LauncherItem)]
        var id: String { title }
    }

    private var sections: [Section] {
        var kills: [(Int, LauncherItem)] = [], qr: [(Int, LauncherItem)] = [], colors: [(Int, LauncherItem)] = [], money: [(Int, LauncherItem)] = [], units: [(Int, LauncherItem)] = [], otp: [(Int, LauncherItem)] = [], calc: [(Int, LauncherItem)] = [], tools: [(Int, LauncherItem)] = [],
            apps: [(Int, LauncherItem)] = [], files: [(Int, LauncherItem)] = [], other: [(Int, LauncherItem)] = []
        for (i, item) in model.items.enumerated() {
            switch item {
            case .kill, .killNote: kills.append((i, item))
            case .qr: qr.append((i, item))
            case .color: colors.append((i, item))
            case .currency: money.append((i, item))
            case .unit: units.append((i, item))
            case .otp, .otpHint: otp.append((i, item))
            case .calc: calc.append((i, item))
            case .command: tools.append((i, item))
            case .app: apps.append((i, item))
            case .file: files.append((i, item))
            case .translate, .askAI, .continueAI: other.append((i, item))
            }
        }
        return [Section(title: String(localized: "结束进程"), rows: kills), Section(title: String(localized: "二维码"), rows: qr), Section(title: String(localized: "颜色"), rows: colors), Section(title: String(localized: "货币换算"), rows: money), Section(title: String(localized: "单位换算"), rows: units), Section(title: String(localized: "计算器"), rows: calc),
                Section(title: String(localized: "两步验证"), rows: otp), Section(title: "Knot", rows: tools),
                Section(title: String(localized: "应用"), rows: apps), Section(title: String(localized: "文件"), rows: files),
                Section(title: String(localized: "命令"), rows: other)]
            .filter { !$0.rows.isEmpty }
            // 分组按结果的实际顺序排，键盘选中的第一项就是显示的第一行
            .sorted { $0.rows[0].0 < $1.rows[0].0 }
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(sections) { section in
                        Text(section.title)
                            .font(.ks(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                        ForEach(section.rows, id: \.item.id) { row in
                            rowView(row.item, index: row.index)
                                .id(row.index)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    // 结束进程：第一下只选中，再点一下才动手
                                    if case .kill = row.item, model.selection != row.index { model.move(row.index - model.selection); return }
                                    model.selection = row.index
                                    activate(row.item)
                                }
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 8)
                .thinScroller()
            }
            .onChange(of: model.selection) { _, i in proxy.scrollTo(i) }
        }
    }

    @ViewBuilder private func rowView(_ item: LauncherItem, index: Int) -> some View {
        let selected = index == model.selection
        switch item {
        case .calc(let v):
            HStack(spacing: 0) {
                calcSide(model.query.trimmingCharacters(in: .whitespaces), caption: String(localized: "算式"))
                Image(systemName: "arrow.right").font(.ks(size: 18, weight: .light)).foregroundStyle(.secondary)
                calcSide(v, caption: String(localized: "结果"))
            }
            .frame(height: UIScale.s(104))
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(selected ? 0.1 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(selected ? 0.15 : 0), lineWidth: 1))
        case .currency(let c):
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    calcSide("\(c.amountText) \(c.from)", caption: CurrencyQuery.displayName(c.from))
                    Image(systemName: "arrow.right").font(.ks(size: 18, weight: .light)).foregroundStyle(.secondary)
                    calcSide(c.resultText.map { "\($0) \(c.to)" } ?? "…", caption: c.resultText == nil ? String(localized: "汇率加载中") : CurrencyQuery.displayName(c.to))
                }
                if let rate = c.rateText { Text(rate).font(.ks(size: 10.5)).foregroundStyle(.tertiary) }
            }
            .frame(height: UIScale.s(120))
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(selected ? 0.1 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(selected ? 0.15 : 0), lineWidth: 1))
        case .qr(let t):
            QRRow(text: t, selected: selected)
        case .kill(let t):
            KillRow(target: t, selected: selected, confirming: model.pendingKill?.id == t.id, ending: model.endingID == t.id)
        case .killNote(let text):
            HStack(spacing: 10) {
                Image(systemName: "info.circle").font(.ks(size: 13)).foregroundStyle(.secondary).frame(width: UIScale.s(22), height: UIScale.s(22))
                Text(text).font(.ks(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .color(let f, let c):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 5).fill(Color(cgColor: c.cgColor))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
                    .frame(width: UIScale.s(22), height: UIScale.s(22))
                Text(verbatim: f.string(c)).font(.system(size: UIScale.s(13.5), design: .monospaced))
                Spacer()
                Text(verbatim: f.title).font(.ks(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .otp(let a):
            OTPRow(account: a, selected: selected)
        case .otpHint(let title, let q):
            HStack(spacing: 10) {
                Image(systemName: "lock.rotation").font(.ks(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: UIScale.s(22), height: UIScale.s(22))
                Text("\(title) 有两步验证码").font(.ks(size: 13)).foregroundStyle(.secondary)
                Spacer()
                Text("2fa \(q)").font(.system(size: UIScale.s(12), design: .monospaced)).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(34))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .unit(let u):
            HStack(spacing: 0) {
                calcSide("\(u.amountText) \(u.fromSymbol)", caption: u.category)
                Image(systemName: "arrow.right").font(.ks(size: 18, weight: .light)).foregroundStyle(.secondary)
                calcSide("\(u.resultText) \(u.toSymbol)", caption: u.category)
            }
            .frame(height: UIScale.s(120))
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(selected ? 0.1 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(selected ? 0.15 : 0), lineWidth: 1))
        case .command(let c):
            HStack(spacing: 10) {
                Image(systemName: c.icon).font(.ks(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: UIScale.s(22), height: UIScale.s(22)).background(RoundedRectangle(cornerRadius: 5).fill(Color.orange.gradient))
                Text(c.title).font(.ks(size: 13.5))
                Text(c.subtitle).font(.ks(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if let key = model.commandHotkeys[c.id] { KeyCap(text: key) }
                Text("Knot").font(.ks(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .app(let a):
            HStack(spacing: 10) {
                Image(nsImage: IconCache.icon(for: a.url)).resizable().frame(width: UIScale.s(22), height: UIScale.s(22))
                Text(a.name).font(.ks(size: 13.5))
                Spacer()
                if let n = appNumber(index) { Text("⌘\(n)").font(.ks(size: 11)).foregroundStyle(.tertiary) }
                Text("应用").font(.ks(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .file(let f):
            HStack(spacing: 10) {
                Image(nsImage: IconCache.icon(for: f.url)).resizable().frame(width: UIScale.s(22), height: UIScale.s(22))
                Text(f.url.lastPathComponent.isEmpty ? "/" : f.url.lastPathComponent).font(.ks(size: 13.5)).lineLimit(1)
                Text((f.displayPath() as NSString).deletingLastPathComponent).font(.ks(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.head)
                Spacer()
                Text(f.isDirectory ? "文件夹" : "文件").font(.ks(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .continueAI(let t):
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.ks(size: 10, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: UIScale.s(22), height: UIScale.s(22)).background(RoundedRectangle(cornerRadius: 5).fill(Color.orange.gradient))
                Text("接着上次对话问").font(.ks(size: 13.5))
                Text(t).font(.ks(size: 13.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                KeyCap(text: "⇧Tab")
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .askAI(let t):
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.ks(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: UIScale.s(22), height: UIScale.s(22)).background(RoundedRectangle(cornerRadius: 5).fill(Color.orange.gradient))
                Text("问 AI").font(.ks(size: 13.5))
                Text(t).font(.ks(size: 13.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                KeyCap(text: "Tab")
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        case .translate(let t):
            HStack(spacing: 10) {
                Image(systemName: "character.bubble.fill").font(.ks(size: 13)).foregroundStyle(.white)
                    .frame(width: UIScale.s(22), height: UIScale.s(22)).background(RoundedRectangle(cornerRadius: 5).fill(Color.blue.gradient))
                Text("翻译").font(.ks(size: 13.5))
                Text(t).font(.ks(size: 13.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text("命令").font(.ks(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(38))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        }
    }

    private func calcSide(_ text: String, caption: String) -> some View {
        VStack(spacing: 8) {
            Text(text).font(.ks(size: 24, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
            Text(caption).font(.ks(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
    }

    private func appNumber(_ index: Int) -> Int? {
        let n = model.items[...index].filter { if case .app = $0 { true } else { false } }.count
        return n <= 9 ? n : nil
    }

    // MARK: 底部操作栏

    private var footer: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: UIScale.s(20), height: UIScale.s(20))
            Text(footerTitle).font(.ks(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            if model.route == .home {
                // Knot 自己占多少内存，开着启动器时 5 秒刷新一次
                // 提示挂在外层：TimelineView 里的内容每 5 秒重建一次；系统提示要等 1～2 秒，这里用自己画的，0.3 秒出来
                TimelineView(.periodic(from: .now, by: 5)) { _ in
                    if let mem = MemoryStats.text(mb: MemoryStats.current().now) {
                        Label(mem, systemImage: "memorychip")
                            .font(.ks(size: 11)).monospacedDigit().foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .hoverTip(String(localized: "Knot 占用的内存"))
            }
            Spacer()
            if let notice = model.notice {
                Label(notice, systemImage: "exclamationmark.circle.fill")
                    .font(.ks(size: 12)).foregroundStyle(.orange).lineLimit(1)
            } else {
            ForEach(Array(footerActions.enumerated()), id: \.offset) { i, a in
                if i > 0 { Rectangle().fill(Color.primary.opacity(0.12)).frame(width: UIScale.s(1), height: UIScale.s(14)) }
                HStack(spacing: 6) {
                    Text(a.0).font(.ks(size: 12, weight: i == 0 ? .medium : .regular))
                        .foregroundStyle(i == 0 ? .primary : .secondary)
                    KeyCap(text: a.1)
                }
            }
            }
        }
        .padding(.horizontal, 14).frame(height: UIScale.s(40))
        .background(Color.primary.opacity(0.03))
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: UIScale.s(1)) }
    }

    private var footerTitle: String {
        if case .ai = model.route { return model.ai.modelTitle.isEmpty ? String(localized: "问 AI") : model.ai.modelTitle }
        return model.route != .home ? model.route.title : "Knot"
    }

    private var footerActions: [(String, String)] {
        if isAI {
            if model.ai.isLoading { return [(String(localized: "停止"), "esc")] }
            if !model.query.trimmingCharacters(in: .whitespaces).isEmpty { return [(String(localized: "追问"), "↩"), (String(localized: "清空"), "esc")] }
            return [(String(localized: "复制回答"), "↩"), (String(localized: "返回"), "esc")]
        }
        if model.route != .home { return [(String(localized: "上下切换"), "↑↓"), (String(localized: "返回"), "esc")] }
        if model.query.trimmingCharacters(in: .whitespaces).isEmpty { return [(String(localized: "点卡片看详情"), "↩"), (String(localized: "关闭"), "esc")] }
        switch model.selected {
        case .app?: return [(String(localized: "打开应用"), "↩"), (String(localized: "快速打开"), "⌘1-9")]
        case .command(let c)?:
            if let key = model.commandHotkeys[c.id] { return [(String(localized: "执行"), "↩"), (String(localized: "快捷键"), key)] }
            return [(String(localized: "执行"), "↩")]
        case .calc?, .currency?, .unit?, .color?: return [(String(localized: "复制结果"), "↩")]
        case .kill(let t)?:
            var hints = [(t.isApp ? String(localized: "退出") : String(localized: "结束"), "↩"), (String(localized: "强制结束"), "⌘↩")]
            if model.canExpand(t) { hints.append((String(localized: "展开"), "Tab")) }
            return hints
        case .killNote?: return []
        case .otp?: return [(String(localized: "复制验证码"), "↩")]
        case .qr?: return [(String(localized: "钉到屏幕"), "↩")]
        case .otpHint?: return [(String(localized: "查看验证码"), "↩")]
        case .translate?: return [(String(localized: "翻译"), "↩"), (String(localized: "问 AI"), "Tab")]
        case .askAI?: return [(String(localized: "问 AI"), "↩")]
        case .continueAI?: return [(String(localized: "接着问"), "↩")]
        case .file?:
            var hints = [(String(localized: "打开"), "↩"), (String(localized: "在 Finder 中显示"), "⌘↩"), (String(localized: "复制路径"), "⌘C")]
            if model.isPathQuery { hints.append((String(localized: "补全"), "Tab")) }
            return hints
        case nil: return []
        }
    }
}

@MainActor
enum IconCache {
    private static let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 300   // 搜文件会经过很多不同的图标，不能一直攒着
        return c
    }()
    static func icon(for url: URL) -> NSImage {
        if let i = cache.object(forKey: url as NSURL) { return i }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(i, forKey: url as NSURL)
        return i
    }
}

/// 启动器窗口
@MainActor
final class LauncherController<Home: View, Detail: View> {
    let model = LauncherViewModel(apps: [], usage: UsageStore())
    private let spotlight = SpotlightSearch()
    private var panel: FloatingPanel?
    private var keyMonitor: Any?
    private var lastScan = Date.distantPast
    private let home: () -> Home
    private let detail: (LauncherRoute, Binding<Int>) -> Detail
    var onTranslate: ((String) -> Void)?
    /// 执行 Knot 自己的功能（ToolCommand.id）
    var onToolCommand: ((String) -> Void)?
    private let rateStore = CurrencyRateStore()
    var onShow: (() -> Void)?
    var onHide: (() -> Void)?
    /// 窗口大小；改了之后下次打开按新尺寸重建窗口
    var size: LauncherSize = .large
    private var builtSize: LauncherSize?
    var panelFrame: CGRect? { panel?.frame }

    init(@ViewBuilder home: @escaping () -> Home, @ViewBuilder detail: @escaping (LauncherRoute, Binding<Int>) -> Detail) {
        self.home = home
        self.detail = detail
        model.fileSearch = { [spotlight] q, done in spotlight.search(q, done: done) }
        model.loadProcesses = { done in
            let apps = NSWorkspace.shared.runningApplications.map(RunningApp.init)
            Task { done(await Task.detached(priority: .userInitiated) { ProcessSnapshot.read(apps: apps) }.value) }
        }
        rescan()
        model.rates = rateStore.rates
        rateStore.onUpdate = { [weak self] in self?.model.rates = $0 }
    }

    private func rescan() {
        lastScan = Date()
        Task.detached(priority: .utility) {
            let apps = AppIndex.scan()
            await MainActor.run { self.model.apps = apps }
        }
    }

    func toggle() {
        if let panel, panel.isVisible { panel.close(); return }
        show()
    }

    func close() { panel?.close() }
    var isShown: Bool { panel?.isVisible == true }

    /// 命令 id → 当前快捷键（显示在搜索结果右侧）
    var commandHotkey: (String) -> String? = { _ in nil }

    func show() {
        if Date().timeIntervalSince(lastScan) > 300 { rescan() }
        var keys: [String: String] = [:]
        for c in ToolCommands.all { if let k = commandHotkey(c.id), !k.isEmpty { keys[c.id] = k } }
        model.commandHotkeys = keys
        model.query = ""
        model.route = .home
        rateStore.refreshIfStale()
        if builtSize != size, let old = panel {
            old.close()
            panel = nil
        }
        UIScale.factor = size.scale
        let p = panel ?? makePanel()
        panel = p
        builtSize = size
        p.showCentered()
        installKeys()
        DispatchQueue.main.async { [weak p] in
            guard let p, let field = Self.findField(in: p.contentView) else { return }
            p.makeFirstResponder(field)
        }
        onShow?()
    }

    private static func findField(in v: NSView?) -> NSTextField? {
        guard let v else { return nil }
        if let f = v as? NSTextField, f.isEditable { return f }
        for s in v.subviews { if let f = findField(in: s) { return f } }
        return nil
    }

    private func makePanel() -> FloatingPanel {
        let p = FloatingPanel(contentRect: NSRect(origin: .zero, size: size.panelSize), closesOnResignKey: true, borderless: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.onCancel = { [weak self] in self?.goBack() ?? false }
        p.contentView = NSHostingView(rootView: LauncherView(model: model, onCommand: { [weak self] in self?.command($0) ?? false },
                                                             activate: { [weak self] in self?.activate($0) },
                                                             home: home, detail: detail))
        p.onClose = { [weak self] in
            self?.removeKeys()
            if let model = self?.model, KillQuery.parse(model.query) != nil { model.query = "" }   // 进程列表不留着
            self?.onHide?()
        }
        return p
    }

    func command(_ sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.moveDown(_:)):
            if model.route != .home { model.moveDetail(1, count: detailCount(model.route)) } else { model.move(1) }
            return true
        case #selector(NSResponder.moveUp(_:)):
            if model.route != .home { model.moveDetail(-1, count: detailCount(model.route)) } else { model.move(-1) }
            return true
        case #selector(NSResponder.insertTab(_:)):
            let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
            // 输入路径时 Tab = 补全成选中的那一项（像终端）
            if model.route == .home, model.isPathQuery {
                if case .file(let f)? = model.selected { model.query = PathQuery.completion(for: f, query: q) }
                return true
            }
            // 一组同名的程序：Tab 展开，一个一个列出来
            if model.route == .home, case .kill(let t)? = model.selected, model.canExpand(t) { model.query = "kill \(t.title)"; return true }
            if model.route == .home, !q.isEmpty { askAI(q) }
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
            if model.route == .home, !q.isEmpty, !model.ai.history.isEmpty { continueAI(q) }
            return true
        case #selector(NSResponder.insertNewline(_:)):
            if case .ai = model.route {
                guard !model.ai.isLoading else { return true }
                let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty {
                    let r = quickAI(q, model.ai.history)
                    model.followUp(q, stream: r?.1)
                } else if !model.ai.answer.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.ai.answer, forType: .string)
                    panel?.close()
                }
                return true
            }
            if model.route == .home, model.query.trimmingCharacters(in: .whitespaces).isEmpty { return true }
            if model.route == .home, let item = model.selected { activate(item) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            if !goBack() { panel?.close() }
            return true
        default: return false
        }
    }

    /// ⌘1～⌘9（输入法不用 ⌘ 组合，不会冲突）
    private func installKeys() {
        removeKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.panel, e.modifierFlags.contains(.command) else { return e }
            // ⌘, 打开设置（这里最早拿到按键，比窗口的快捷键处理更稳）
            if FloatingPanel.isCommandComma(e), let open = FloatingPanel.openSettings {
                open()
                self.panel?.close()
                return nil
            }
            // 选中进程时：⌘↩ 强制结束
            if case .kill(let t)? = self.model.selected, self.model.route == .home, e.keyCode == 36 || e.keyCode == 76 {
                self.end(t, force: true)
                return nil
            }
            // 选中文件时：⌘↩ 在 Finder 中显示，⌘C 复制路径
            if case .file(let f)? = self.model.selected, self.model.route == .home {
                if e.keyCode == 36 || e.keyCode == 76 {
                    self.panel?.close()
                    NSWorkspace.shared.activateFileViewerSelecting([f.url])
                    return nil
                }
                if e.charactersIgnoringModifiers?.lowercased() == "c" {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(f.url.path, forType: .string)
                    self.panel?.close()
                    return nil
                }
            }
            guard let n = Int(e.charactersIgnoringModifiers ?? ""), (1...9).contains(n), let app = self.model.app(at: n) else { return e }
            self.activate(.app(app))
            return nil
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    func activate(_ item: LauncherItem) {
        switch item {
        case .app(let a):
            model.recordLaunch(a)
            panel?.close()
            NSWorkspace.shared.openApplication(at: a.url, configuration: NSWorkspace.OpenConfiguration())
        case .calc(let v):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(v.replacingOccurrences(of: ",", with: ""), forType: .string)
            panel?.close()
        case .currency(let c):
            guard let r = c.resultText else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(r.replacingOccurrences(of: ",", with: ""), forType: .string)
            panel?.close()
        case .unit(let u):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(u.copyText, forType: .string)
            panel?.close()
        case .kill(let t):
            end(t, force: false)
        case .killNote:
            break
        case .color(let f, let c):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(f.string(c), forType: .string)
            panel?.close()
        case .otp(let a):
            NSPasteboard.general.copySecret(a.code())
            panel?.close()
        case .otpHint(_, let q):
            model.query = "2fa \(q)"
        case .qr(let t):
            guard let image = QRCodeImage.make(t, pixels: 640) else { NSSound.beep(); return }
            panel?.close()
            // 钉在鼠标所在屏的正中间，300 点见方，手机好扫；钉图上右键可以复制、保存
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let f = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 800, height: 600)
            PinWindow.pin(image, scale: CGFloat(image.width) / 300, at: CGRect(x: f.midX - 150, y: f.midY - 150, width: 300, height: 300))
        case .command(let c):
            // 两步验证码：有账号就留在启动器里进入 2fa 模式，没有账号走下面去打开设置页
            if c.id == ToolCommands.twoFactor.id, model.enterTwoFactorMode() { return }
            if c.id == ToolCommands.kill.id { model.query = "kill "; return }
            // 打开设置窗口的：先开窗口再关启动器。反过来的话焦点先还给原来的 App，设置窗口会被它盖在下面
            if ToolCommands.opensSettingsWindow.contains(c.id) {
                onToolCommand?(c.id)
                panel?.close()
                return
            }
            panel?.close()
            // 等启动器收起来再执行（截图 / 录屏要先定格屏幕）
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.onToolCommand?(c.id) }
        case .askAI(let q):
            askAI(q)
        case .continueAI(let q):
            continueAI(q)
        case .translate(let t):
            panel?.close()
            onTranslate?(t)
        case .file(let f):
            panel?.close()
            NSWorkspace.shared.open(f.url)
        }
    }

    /// 问 AI 用哪个模型：返回（显示名, 回答流）；没配模型返回 nil
    var quickAI: (String, [AIClient.Turn]) -> (String, AsyncThrowingStream<String, Error>)? = { _, _ in nil }

    /// 有没有能用的 AI（没配置时按 Tab 只给提示，不进回答页）
    var aiAvailable: () -> Bool = { true }
    private var noticeTask: Task<Void, Never>?

    private func showNoAIHint() {
        showNotice(String(localized: "还没有配置 AI：在 设置 → AI 里添加（Claude Code、OpenAI、DeepSeek 等）"))
    }

    private func showNotice(_ text: String?) {
        model.notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.model.notice = nil
            self?.model.pendingKill = nil
        }
    }

    private let killer = ProcessKiller()

    /// 结束进程，启动器留着，结束后刷新列表
    private func end(_ t: KillTarget, force: Bool) {
        // 按住回车不放会一直重复：不能让它一个接一个地关下去
        if let e = NSApp.currentEvent, e.type == .keyDown, e.isARepeat { return }
        guard model.endingID == nil else { return }
        guard model.confirmKill(t, force: force) else { showNotice(t.confirmText(force: force)); return }
        showNotice(nil)
        model.endingID = t.id
        Task {
            let outcome = await killer.end(t, force: force)
            knotLog("end process: app=\(t.isApp) count=\(t.processes.count) force=\(force) \(outcome)")
            model.endingID = nil
            if let text = t.text(for: outcome) { showNotice(text) }
            model.reloadProcesses()
        }
    }

    private func askAI(_ q: String) {
        guard aiAvailable() else { showNoAIHint(); return }
        let r = quickAI(q, [])
        model.ask(q, modelTitle: r?.0, stream: r?.1)
    }

    private func continueAI(_ q: String) {
        guard aiAvailable() else { showNoAIHint(); return }
        let r = quickAI(q, model.ai.history)
        if let title = r?.0 { model.ai.modelTitle = title }
        model.continueConversation(q, stream: r?.1)
    }

    /// 详情页有几行（↑↓ 切换日期用）
    var detailCount: (LauncherRoute) -> Int = { _ in 0 }

    func open(_ route: LauncherRoute) {
        model.detailIndex = 0
        model.route = route
        focusField()
    }

    /// esc：详情页 → 首页，有输入 → 清空；都没有返回 false（关闭）
    @discardableResult func goBack() -> Bool {
        // 回答页：正在出字 → 停止；输入框有字 → 清空；否则返回首页
        if case .ai = model.route {
            if model.ai.isLoading { model.ai.cancel(); return true }
            if !model.query.isEmpty { model.query = ""; return true }
        }
        if model.route != .home {
            model.route = .home
            focusField()
            return true
        }
        if !model.query.isEmpty {
            model.query = ""
            return true
        }
        return false
    }

    private func focusField() {
        DispatchQueue.main.async { [weak self] in
            guard let p = self?.panel, let field = Self.findField(in: p.contentView) else { return }
            p.makeFirstResponder(field)
        }
    }
}

/// 启动器里「kill」的一行：图标、名字、说明，右边是占多少内存
struct KillRow: View {
    let target: KillTarget
    let selected: Bool
    /// 按过一次、等着按第二次
    let confirming: Bool
    let ending: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let path = target.appPath {
                Image(nsImage: IconCache.icon(for: URL(fileURLWithPath: path))).resizable().frame(width: UIScale.s(22), height: UIScale.s(22))
            } else {
                Image(systemName: target.isGroup ? "square.stack.3d.up" : "terminal").font(.ks(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: UIScale.s(22), height: UIScale.s(22)).background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
            }
            Text(verbatim: target.title).font(.ks(size: 13.5)).lineLimit(1).layoutPriority(1)
            Text(verbatim: target.detail).font(.ks(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            if ending { Text("正在结束…").font(.ks(size: 12)).foregroundStyle(.secondary) }
            else { Text(verbatim: MemoryStats.text(mb: max(1, Int(target.memory >> 20))) ?? "").font(.ks(size: 12)).monospacedDigit().foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10).frame(height: UIScale.s(38))
        .background(RoundedRectangle(cornerRadius: 8).fill(confirming ? Color.red.opacity(0.25) : selected ? Color.primary.opacity(0.1) : .clear))
    }
}

/// 启动器里「qr 内容」的那一行：左边二维码预览，右边内容和用法
struct QRRow: View {
    let text: String
    let selected: Bool
    @State private var image: CGImage?
    @State private var tooLong = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.white)
                if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable().padding(2) }
                if tooLong { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            .frame(width: UIScale.s(84), height: UIScale.s(84))
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.ks(size: 13)).lineLimit(2).truncationMode(.middle)
                Text(tooLong ? String(localized: "内容太长，二维码装不下") : String(localized: "回车钉到屏幕，用手机扫；钉图上右键可以复制、保存"))
                    .font(.ks(size: 11)).foregroundStyle(tooLong ? .orange : .secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(selected ? 0.1 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(selected ? 0.15 : 0), lineWidth: 1))
        .task(id: text) {
            image = QRCodeImage.make(text, pixels: 168)
            tooLong = image == nil
        }
    }
}
