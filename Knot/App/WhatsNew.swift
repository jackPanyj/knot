import AppKit
import SwiftUI

/// 解析 CHANGELOG.md：「## 版本 · 日期」下面按「### 小节」分组，每条「- 中文 · English」
enum Changelog {
    struct Group: Equatable { let title: String; let items: [String] }

    static func groups(for version: String, in markdown: String) -> [Group] {
        var groups: [Group] = []
        var inSection = false
        var title: String?
        var items: [String] = []
        func flush() {
            if let title, !items.isEmpty { groups.append(Group(title: title, items: items)) }
            items = []
        }
        for raw in markdown.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                if inSection { break }
                let head = line.dropFirst(3).split(separator: " ").first.map(String.init) ?? ""
                inSection = head == version
                continue
            }
            guard inSection else { continue }
            if line.hasPrefix("### ") {
                flush()
                title = String(line.dropFirst(4))
            } else if line.hasPrefix("- ") {
                items.append(String(line.dropFirst(2)))
            }
        }
        if inSection { flush() }
        return groups
    }

    /// 「中文 · English」按界面语言取一半；没有分隔符就原样
    static func localized(_ s: String, chinese: Bool) -> String {
        guard let r = s.range(of: " · ") else { return s }
        return String(chinese ? s[..<r.lowerBound] : s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
    }

    static var bundled: String {
        Bundle.main.url(forResource: "CHANGELOG", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}

/// 更新后提示「这一版更新了什么」
enum WhatsNew {
    static let fullChangelogURL = URL(string: "https://github.com/\(FeedbackBundle.repo)/blob/main/CHANGELOG.md")!

    /// 升级了（不是新装、不是降级）且这一版还没看过
    static func shouldShow(lastSeen: String?, current: String) -> Bool {
        guard let lastSeen else { return false }
        return UpdateChecker.isNewer(current, than: lastSeen)
    }

    /// 还没记录过时：之前用过 Knot 的算升级（从 "0" 起），新装的直接记成当前版本
    static func initialLastSeen(stored: String?, existingUser: Bool, current: String) -> String {
        stored ?? (existingUser ? "0" : current)
    }

    static var chinese: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("zh") ?? false }
}

@MainActor
final class WhatsNewWindow {
    private static var window: NSWindow?

    static func show(version: String = UpdateChecker.currentVersion) {
        let groups = Changelog.groups(for: version, in: Changelog.bundled)
        let view = WhatsNewView(version: version, groups: groups, chinese: WhatsNew.chinese) { window?.close() }
        let w = window ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
                                   styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = String(localized: "更新内容")
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.collectionBehavior.insert(.moveToActiveSpace)
        w.contentView = NSHostingView(rootView: view)
        w.setContentSize(w.contentView!.fittingSize)
        if window == nil { w.center() }
        window = w
        w.orderFrontRegardless()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
}

struct WhatsNewView: View {
    let version: String
    let groups: [Changelog.Group]
    let chinese: Bool
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Knot \(version)").font(.title2.weight(.semibold))
                    Text("这一版更新了什么").foregroundStyle(.secondary)
                }
            }
            if groups.isEmpty {
                Text("这一版没有写更新说明。").foregroundStyle(.secondary)
            }
            ForEach(groups, id: \.title) { g in
                VStack(alignment: .leading, spacing: 6) {
                    Text(Changelog.localized(g.title, chinese: chinese)).font(.headline)
                    ForEach(g.items, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").foregroundStyle(.secondary)
                            Text((try? AttributedString(markdown: Changelog.localized(item, chinese: chinese))) ?? AttributedString(item))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            HStack {
                Button("查看全部更新记录") { NSWorkspace.shared.open(WhatsNew.fullChangelogURL) }
                    .buttonStyle(.link)
                Spacer()
                Button("好") { close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 20)
        .frame(width: 480, alignment: .leading)
    }
}
