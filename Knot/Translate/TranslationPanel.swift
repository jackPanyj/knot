@preconcurrency import Translation
import Combine
import AppKit
import SwiftUI

/// 原文输入框：↩ 翻译，⇧↩ 换行，esc 关闭；输入法正在拼字时这些键交给输入法
final class SourceTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText() {
            let mods = event.modifierFlags.intersection([.shift, .option, .control, .command])
            if event.keyCode == 36 || event.keyCode == 76, mods.isEmpty || mods == .command {
                onSubmit?()
                return
            }
            if event.keyCode == 53 {
                onEscape?()
                return
            }
        }
        super.keyDown(with: event)
    }
}

struct SourceEditor: NSViewRepresentable {
    @Binding var text: String
    var onSubmit: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        ThinScrollers.apply(to: scroll)
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let tv = SourceTextView()
        tv.isRichText = false
        tv.allowsUndo = true
        tv.font = .systemFont(ofSize: 17)
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 4, height: 7)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.delegate = context.coordinator
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? SourceTextView else { return }
        context.coordinator.parent = self
        tv.onSubmit = onSubmit
        tv.onEscape = onEscape
        if tv.string != text { tv.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SourceEditor
        init(_ parent: SourceEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
        }
    }
}

/// 每种翻译服务的图标和颜色、语言名
enum ServiceStyle {
    static func icon(_ kind: TranslationServiceConfig.Kind, _ provider: AIProvider.Kind? = nil) -> String {
        switch kind {
        case .apple: "apple.logo"
        case .google: "g.circle.fill"
        default: icon(provider ?? .claudeSubscription)
        }
    }

    static func tint(_ kind: TranslationServiceConfig.Kind, _ provider: AIProvider.Kind? = nil) -> Color {
        switch kind {
        case .apple: .gray
        case .google: .blue
        default: tint(provider ?? .claudeSubscription)
        }
    }

    static func icon(_ p: AIProvider.Kind) -> String {
        switch p {
        case .claudeSubscription: "sparkles"
        case .anthropic: "a.circle.fill"
        case .openAI: "circle.hexagongrid.fill"
        case .deepseek: "water.waves"
        case .openRouter: "arrow.triangle.branch"
        case .ollama: "desktopcomputer"
        case .openAICompatible: "bolt.fill"
        }
    }

    static func tint(_ p: AIProvider.Kind) -> Color {
        switch p {
        case .claudeSubscription: .orange
        case .anthropic: .brown
        case .openAI: .green
        case .deepseek: .indigo
        case .openRouter: .purple
        case .ollama: .gray
        case .openAICompatible: .teal
        }
    }

    static func languageName(_ l: Locale.Language?) -> String {
        guard let l else { return String(localized: "自动检测") }
        if l.languageCode == .chinese { return l.script == .hanTraditional ? String(localized: "繁体中文") : String(localized: "简体中文") }
        return Locale(identifier: "zh_CN").localizedString(forLanguageCode: l.minimalIdentifier) ?? l.minimalIdentifier
    }
}

/// 照启动器的样子：圆角毛玻璃，上面原文，中间语言条，下面各服务的结果卡，最下面按键提示
struct TranslationPanelView: View {
    @ObservedObject var model: TranslationViewModel
    var close: () -> Void
    /// 离屏渲染检查时关掉毛玻璃
    var material = true

    private static let targets: [(String, Locale.Language?)] = [
        (String(localized: "自动"), nil),
        (String(localized: "简体中文"), Locale.Language(identifier: "zh-Hans")),
        (String(localized: "英语"), Locale.Language(identifier: "en")),
        (String(localized: "日语"), Locale.Language(identifier: "ja")),
        (String(localized: "韩语"), Locale.Language(identifier: "ko")),
        (String(localized: "繁体中文"), Locale.Language(identifier: "zh-Hant")),
        (String(localized: "法语"), Locale.Language(identifier: "fr")),
        (String(localized: "德语"), Locale.Language(identifier: "de")),
        (String(localized: "西班牙语"), Locale.Language(identifier: "es")),
    ]

    var body: some View {
        VStack(spacing: 0) {
            source
            languageBar
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .background { if material { VisualEffectBackground() } else { Color(white: 0.13) } }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }

    private var source: some View {
        ZStack(alignment: .topLeading) {
            SourceEditor(text: $model.source, onSubmit: { model.run() }, onEscape: close)
            if model.source.isEmpty {
                Text("输入或粘贴要翻译的文字…")
                    .foregroundStyle(.tertiary).font(.system(size: 17))
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 92)
        .padding(.horizontal, 12).padding(.top, 12)
    }

    private var languageBar: some View {
        HStack(spacing: 6) {
            Text(ServiceStyle.languageName(model.results.isEmpty ? nil : model.detected))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            Menu {
                ForEach(Self.targets.indices, id: \.self) { i in
                    Button {
                        model.targetOverride = Self.targets[i].1
                        model.run()
                    } label: {
                        if Self.targets[i].1 == model.targetOverride { Label(Self.targets[i].0, systemImage: "checkmark") } else { Text(Self.targets[i].0) }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(targetLabel).font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8).frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false)
            .help("目标语言")
            Spacer()
            iconButton("arrow.clockwise", help: String(localized: "重新翻译（⌘↩）")) { model.run() }
                .keyboardShortcut(.return, modifiers: .command)
            iconButton(model.pinned ? "pin.fill" : "pin", help: model.pinned ? String(localized: "取消钉住") : String(localized: "钉住：点别处不关闭"),
                       active: model.pinned) { model.pinned.toggle() }
        }
        .padding(.horizontal, 16).frame(height: 38)
    }

    /// 自动时显示实际会翻成什么
    private var targetLabel: String {
        if let o = model.targetOverride { return ServiceStyle.languageName(o) }
        return model.results.isEmpty || model.target == nil ? String(localized: "自动") : String(localized: "自动 · ") + ServiceStyle.languageName(model.target)
    }

    @ViewBuilder private var content: some View {
        if model.results.isEmpty && model.dictionary == nil {
            VStack(spacing: 8) {
                Image(systemName: "character.bubble").font(.system(size: 26)).foregroundStyle(.tertiary)
                Text("中文翻成英文，其他语言翻成简体中文").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let def = model.dictionary { dictionaryCard(def) }
                    ForEach(model.results) { ResultCard(result: $0, source: model.detected, target: model.target, retry: { model.run() }) }
                }
                .padding(12)
                .thinScroller()
            }
        }
    }

    private func iconButton(_ name: String, help: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? Color.orange : .secondary)
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.orange.opacity(0.15) : Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain).focusable(false).help(help)
    }

    /// Bob 式词典卡：单词、英/美音标（点喇叭朗读）、按词性一行一行的释义
    private func dictionaryCard(_ e: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ServiceHeader(icon: "character.book.closed.fill", tint: .indigo, name: String(localized: "词典"), loading: false)
            Text(e.word).font(.system(size: 20, weight: .semibold)).textSelection(.enabled)
            if !e.phonetics.isEmpty {
                HStack(spacing: 14) {
                    ForEach(Array(e.phonetics.enumerated()), id: \.offset) { _, p in
                        Button { Speaker.shared.speak(e.word, localeID: p.locale) } label: {
                            HStack(spacing: 4) {
                                if !p.label.isEmpty { Text(p.label).foregroundStyle(.secondary) }
                                Text("/\(p.ipa)/")
                                Image(systemName: "speaker.wave.2.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            .font(.system(size: 12.5))
                        }
                        .buttonStyle(.plain).focusable(false).help("朗读")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(e.senses.enumerated()), id: \.offset) { _, s in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(s.pos).font(.system(size: 12, weight: .medium, design: .serif)).italic()
                            .foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                        Text(s.meanings.joined(separator: "；")).font(.system(size: 13.5)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .cardStyle()
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "character.bubble.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5).fill(Color.blue.gradient))
            Text("翻译").font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            ForEach(Array([(String(localized: "翻译"), "↩"), (String(localized: "换行"), "⇧↩"), (String(localized: "关闭"), "esc")].enumerated()), id: \.offset) { i, a in
                if i > 0 { Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 14) }
                HStack(spacing: 6) {
                    Text(a.0).font(.system(size: 12, weight: i == 0 ? .medium : .regular)).foregroundStyle(i == 0 ? .primary : .secondary)
                    KeyCap(text: a.1)
                }
            }
        }
        .padding(.horizontal, 14).frame(height: 40)
        .background(Color.primary.opacity(0.03))
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
    }
}

private struct ServiceHeader: View {
    var icon: String
    var tint: Color
    var name: String
    var loading: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5).fill(tint.gradient))
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            if loading { ProgressView().controlSize(.mini) }
        }
    }
}

/// 点了才弹系统的下载框（系统翻译的语言包），下完重新翻译
@available(macOS 15, *)
private struct LanguagePackButton: View {
    var source: Locale.Language
    var target: Locale.Language
    var done: () -> Void
    @State private var config: TranslationSession.Configuration?

    var body: some View {
        Button(String(localized: "下载语言包")) {
            if config == nil { config = .init(source: source, target: target) } else { config?.invalidate() }
        }
        .controlSize(.small)
        .translationTask(config) { session in
            do {
                try await session.prepareTranslation()
                knotLog("translation language pack ready: \(source.minimalIdentifier) → \(target.minimalIdentifier)")
                done()
            } catch {
                knotLog("translation language pack download failed: \(error.localizedDescription)", level: "warn")
            }
        }
    }
}

/// 一个服务的结果：鼠标移上去才显示朗读、复制
private struct ResultCard: View {
    var result: ServiceResult
    var source: Locale.Language?
    var target: Locale.Language?
    var retry: () -> Void = {}
    @State private var hover = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ServiceHeader(icon: ServiceStyle.icon(result.kind, result.providerKind), tint: ServiceStyle.tint(result.kind, result.providerKind), name: result.name,
                              loading: result.state == .loading)
                Spacer()
                if !result.text.isEmpty {
                    HStack(spacing: 2) {
                        action("speaker.wave.2", String(localized: "朗读")) { Speaker.shared.speak(result.text, language: target) }
                        action(copied ? "checkmark" : "doc.on.doc", copied ? String(localized: "已复制") : String(localized: "复制")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(result.text, forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                        }
                    }
                    .opacity(hover || copied ? 1 : 0)
                }
            }
            switch result.state {
            case .failed(let msg):
                Label(msg, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(.orange)
                    .textSelection(.enabled)
                if result.needsLanguagePack, let source, let target, #available(macOS 15, *) {
                    LanguagePackButton(source: source, target: target, done: retry)
                }
            default:
                if result.text.isEmpty {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.07)).frame(width: 160, height: 12)
                } else {
                    Text(result.text).font(.system(size: 15)).lineSpacing(3).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .cardStyle()
        .onHover { hover = $0 }
    }

    private func action(_ icon: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain).focusable(false).help(help)
    }
}

private extension View {
    func cardStyle() -> some View {
        padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

/// 翻译窗口
@MainActor
final class TranslationPanelController {
    private let settings: AppSettings
    private let model = TranslationViewModel(engines: [])
    private var panel: FloatingPanel?
    private var pinObserver: Any?

    init(settings: AppSettings) { self.settings = settings }

    /// text 为空或不可翻译时进入输入模式；near 为空时在屏幕中间显示
    func show(text: String?, near: CGPoint?) {
        model.cancel()
        model.engines = TranslationServiceConfig.usable(settings.translationServices.filter(\.enabled)).map { ($0, TranslationEngineFactory.make($0, providers: settings.aiProviders)) }
        model.providerKinds = Dictionary(settings.aiProviders.map { ($0.id, $0.kind) }, uniquingKeysWith: { a, _ in a })
        model.targetOverride = settings.targetLanguageOverride.map { Locale.Language(identifier: $0) }
        let p = panel ?? makePanel()
        panel = p
        p.closesOnResignKey = !model.pinned
        if let text, LanguageRouter.isTranslatable(text) {
            model.source = text
            model.run()
        } else {
            model.source = ""
            model.results = []
            model.dictionary = nil
        }
        if near != nil { p.showNearMouse() } else { p.showCentered() }
        // 第一次显示时 SwiftUI 还没把输入框挂进窗口，等下一轮再给它焦点
        DispatchQueue.main.async { [weak p] in
            guard let p, let tv = Self.findSourceView(in: p.contentView) else { return }
            p.makeFirstResponder(tv)
            tv.selectAll(nil)
        }
    }

    private static func findSourceView(in view: NSView?) -> SourceTextView? {
        guard let view else { return nil }
        if let tv = view as? SourceTextView { return tv }
        for sub in view.subviews { if let tv = findSourceView(in: sub) { return tv } }
        return nil
    }

    private func makePanel() -> FloatingPanel {
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 480), closesOnResignKey: true, borderless: true)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.contentView = NSHostingView(rootView: TranslationPanelView(model: model, close: { [weak p] in p?.close() }))
        p.onClose = { [weak self] in
            self?.model.cancel()
            Speaker.shared.stop()
        }
        pinObserver = model.$pinned.sink { [weak p] pinned in p?.closesOnResignKey = !pinned }
        return p
    }
}
