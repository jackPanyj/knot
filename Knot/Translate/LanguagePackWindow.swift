import AppKit
@preconcurrency import Translation
import SwiftUI

/// 系统翻译语言包的下载窗口：系统的下载确认框挂在这个窗口上
@available(macOS 15, *)
@MainActor
enum LanguagePackWindow {
    /// 窗口复用，不每次新建（见 CLAUDE.md：关掉的窗口不一定会被释放）
    private static var window: NSWindow?

    static func present(source: Locale.Language, target: Locale.Language, done: @escaping () -> Void) {
        knotLog("translation language pack: asking \(source.minimalIdentifier) → \(target.minimalIdentifier)")
        let w = window ?? makeWindow()
        window = w
        w.contentView = NSHostingView(rootView: LanguagePackView(source: source, target: target) { ok in
            if ok { w.orderOut(nil); done() }
        })
        w.center()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    private static func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 150), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = String(localized: "下载翻译语言包")
        w.isReleasedWhenClosed = false
        return w
    }
}

@available(macOS 15, *)
private struct LanguagePackView: View {
    var source: Locale.Language
    var target: Locale.Language
    var finished: (Bool) -> Void
    @State private var config: TranslationSession.Configuration?
    @State private var status = String(localized: "正在请求系统下载…")

    var body: some View {
        VStack(spacing: 10) {
            Text("\(Self.name(source)) → \(Self.name(target))").font(.headline)
            Text(status).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(width: 380, height: 150)
        .onAppear { config = .init(source: source, target: target) }
        .translationTask(config) { session in
            knotLog("translation language pack: prepare started")
            do {
                try await session.prepareTranslation()
                knotLog("translation language pack ready: \(source.minimalIdentifier) → \(target.minimalIdentifier)")
                finished(true)
            } catch {
                knotLog("translation language pack download failed: \(error.localizedDescription)", level: "warn")
                status = String(localized: "没下载成功：\(error.localizedDescription)\n也可以在 系统设置 → 通用 → 语言与地区 → 翻译语言 里下载。")
                finished(false)
            }
        }
    }

    private static func name(_ l: Locale.Language) -> String {
        Locale.current.localizedString(forIdentifier: l.minimalIdentifier) ?? l.minimalIdentifier
    }
}
