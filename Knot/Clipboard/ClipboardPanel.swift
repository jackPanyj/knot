import AppKit
import SwiftUI
import ImageIO
import Combine

/// 剪贴板历史面板的数据
@MainActor
final class ClipboardPanelModel: ObservableObject {
    @Published var query = "" { didSet { reload() } }
    /// 换类型后选中第一条，直接回车就能粘贴
    @Published var category = ClipboardCategory.all { didSet { if category != oldValue { selectedID = nil; reload() } } }
    @Published var items: [ClipboardItem] = []
    @Published var selectedID: Int64?
    /// 正在改的那条；nil 是没在改
    @Published private(set) var editing: ClipboardItem?
    @Published var draft = ""
    let store: ClipboardStore
    /// 列表里的小缩略图（每张约 40 KB），只留最近看过的
    private let thumbs: NSCache<NSNumber, NSImage> = { let c = NSCache<NSNumber, NSImage>(); c.countLimit = 100; return c }()
    /// bundle ID → App 名字和图标（查一次就记住）
    private var apps: [String: (name: String, icon: NSImage)?] = [:]

    init(store: ClipboardStore) { self.store = store }

    func reload() {
        items = (try? store.items(matching: query, category: category, limit: 300)) ?? []
        if selectedID == nil || !items.contains(where: { $0.id == selectedID }) { selectedID = items.first?.id }
    }

    var selected: ClipboardItem? { items.first { $0.id == selectedID } }

    /// 开始改选中的这条；不是文字返回 false
    func beginEdit() -> Bool {
        guard let item = selected, item.isEditable else { return false }
        draft = item.text
        editing = item
        return true
    }

    func cancelEdit() {
        guard editing != nil else { return }
        editing = nil
        draft = ""
    }

    /// 存下改好的内容并选中它；内容是空的或没存成返回 nil，还留在编辑里
    func saveEdit() -> ClipboardItem? {
        guard let item = editing else { return nil }
        do {
            guard let saved = try store.updateText(item.id, to: draft) else { return nil }
            cancelEdit()
            selectedID = saved.id
            reload()
            // 改完不符合当前的搜索或类型了：清掉条件，免得以为没存上
            if selectedID != saved.id {
                query = ""
                category = .all
                selectedID = saved.id
            }
            return saved
        } catch {
            knotLog("clipboard edit error: \(error)", level: "error")
            return nil
        }
    }

    private func app(_ bundleID: String?) -> (name: String, icon: NSImage)? {
        guard let bundleID else { return nil }
        if let hit = apps[bundleID] { return hit }
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { url in
            (FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), NSWorkspace.shared.icon(forFile: url.path))
        }
        apps[bundleID] = found
        return found
    }
    func appName(_ bundleID: String?) -> String? { app(bundleID)?.name }
    func appIcon(_ bundleID: String?) -> NSImage? { app(bundleID)?.icon }

    func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        let idx = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[min(max(idx + delta, 0), items.count - 1)].id
    }

    func thumbnail(_ item: ClipboardItem, maxPixel: Int) -> NSImage? {
        if maxPixel <= 96, let t = thumbs.object(forKey: item.id as NSNumber) { return t }
        guard let path = item.payloadPath,
              let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        if maxPixel <= 96 { thumbs.setObject(img, forKey: item.id as NSNumber) }
        return img
    }
}

struct ClipboardPanelView: View {
    @ObservedObject var model: ClipboardPanelModel
    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()
    @FocusState private var searchFocused: Bool

    /// 底栏的按键提示（和启动器同一种样子）
    static let actions: [(String, String)] = [
        (String(localized: "粘贴"), "↩"), (String(localized: "复制"), "⌘C"), (String(localized: "贴到屏幕"), "⌘T"),
        (String(localized: "置顶"), "⌘P"), (String(localized: "删除"), "⌘⌫"),
    ]
    static let editActions: [(String, String)] = [
        (String(localized: "保存并粘贴"), "⌘↩"), (String(localized: "保存"), "⌘S"), (String(localized: "取消"), "esc"),
    ]
    /// 正在改就换成编辑的按键；选中的是文字才有「编辑」
    private var hints: [(String, String)] {
        if model.editing != nil { return Self.editActions }
        guard model.selected?.isEditable == true else { return Self.actions }
        return Array(Self.actions.prefix(2)) + [(String(localized: "编辑"), "⌘E")] + Self.actions.dropFirst(2)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.on.clipboard").font(.ks(size: 16)).foregroundStyle(.secondary)
                TextField("搜索剪贴板历史", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.ks(size: 18))
                    .focused($searchFocused)
                categories
            }
            .padding(.horizontal, 16).frame(height: UIScale.s(54))
            .disabled(model.editing != nil).opacity(model.editing == nil ? 1 : 0.4)
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            if model.items.isEmpty, model.editing == nil {
                Spacer()
                Text(model.query.isEmpty && model.category == .all ? String(localized: "还没有记录") : String(localized: "没有匹配的记录")).foregroundStyle(.secondary)
                Spacer()
            } else {
                HStack(spacing: 0) {
                    list.frame(width: UIScale.s(300))
                        .disabled(model.editing != nil).opacity(model.editing == nil ? 1 : 0.4)
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1)
                    Group { if let item = model.editing { editor(item) } else { preview } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            footer
        }
        .background(FrostedBackground())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .onAppear { searchFocused = true }
        .onChange(of: model.editing == nil) { _, done in
            // 改完把光标还给搜索框（等它重新可用之后）
            if done { DispatchQueue.main.async { searchFocused = true } }
        }
    }

    /// 搜索框右边的类型按钮：点一下或按 Tab 切换
    private var categories: some View {
        HStack(spacing: 2) {
            ForEach(ClipboardCategory.allCases, id: \.self) { c in
                let on = c == model.category
                Text(c.title)
                    .font(.ks(size: 12, weight: on ? .medium : .regular))
                    .foregroundStyle(on ? .primary : .secondary)
                    .padding(.horizontal, 9).frame(height: UIScale.s(24))
                    .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.primary.opacity(0.14) : .clear))
                    .contentShape(Rectangle())
                    .onTapGesture { model.category = c }
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            KeyCap(text: "⇥").padding(.leading, 6)
        }
        .fixedSize()
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard").font(.ks(size: 12)).foregroundStyle(.secondary)
            Text(model.items.isEmpty ? String(localized: "剪贴板历史") : String(localized: "剪贴板历史 · \(model.items.count) 条"))
                .font(.ks(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            ForEach(Array(hints.enumerated()), id: \.offset) { i, a in
                if i > 0 { Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: UIScale.s(14)) }
                HStack(spacing: 6) {
                    Text(a.0).font(.ks(size: 12, weight: i == 0 ? .medium : .regular)).foregroundStyle(i == 0 ? .primary : .secondary)
                    KeyCap(text: a.1)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 14).frame(height: UIScale.s(40))
        .background(Color.primary.opacity(0.03))
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        row(item, index: index)
                            .id(item.id)
                            .onTapGesture { model.selectedID = item.id }
                            // 同时识别：单击马上选中，不用等着看是不是双击
                            .simultaneousGesture(TapGesture(count: 2).onEnded { model.selectedID = item.id; _ = model.beginEdit() })
                    }
                }
                .padding(8)
                .thinScroller()
            }
            .id(model.category) // 换类型后从头开始看
            .onChange(of: model.selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    /// 一条：左边类型图标（图片是缩略图），中间内容和「来源 · 多久前」，右边置顶和 ⌘1～9
    private func row(_ item: ClipboardItem, index: Int) -> some View {
        let selected = item.id == model.selectedID
        return HStack(spacing: 10) {
            icon(item)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(item)).font(.ks(size: 13)).lineLimit(1).truncationMode(.tail)
                Text(subtitle(item)).font(.ks(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.pinned { Image(systemName: "pin.fill").font(.ks(size: 10)).foregroundStyle(.orange) }
            if index < 9 { Text("⌘\(index + 1)").font(.ks(size: 10)).monospacedDigit().foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.12) : .clear))
        .contentShape(Rectangle())
    }

    @ViewBuilder private func icon(_ item: ClipboardItem) -> some View {
        let side = UIScale.s(30)
        if item.kind == .image, let t = model.thumbnail(item, maxPixel: 96) {
            Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
                .frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        } else if let c = item.color {
            RoundedRectangle(cornerRadius: 6).fill(Color(cgColor: c.cgColor))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
                .frame(width: side, height: side)
        } else {
            Image(systemName: symbol(item)).font(.ks(size: 13)).foregroundStyle(.secondary)
                .frame(width: side, height: side)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
        }
    }

    private func symbol(_ item: ClipboardItem) -> String {
        switch item.category {
        case .image: "photo"
        case .files: "doc"
        case .link: "link"
        case .text, .all: item.kind == .richText ? "textformat" : "text.alignleft"
        }
    }

    private func title(_ item: ClipboardItem) -> String {
        switch item.kind {
        case .image: String(localized: "图片")
        case .files: item.fileURLs.map(\.lastPathComponent).joined(separator: ", ")
        // 只取开头：列表只显示一行，把 1 MB 的文字整段拿去排版会多占 50 MB 内存
        default: String(item.text.drop(while: \.isWhitespace).prefix(200)).replacingOccurrences(of: "\n", with: " ")
        }
    }

    /// 来源 App · 多久前
    private func subtitle(_ item: ClipboardItem) -> String {
        let when = Self.relative.localizedString(for: item.lastUsedAt, relativeTo: Date())
        guard let app = model.appName(item.sourceBundleID) else { return when }
        return "\(app) · \(when)"
    }

    /// 改内容：盖在预览的位置上
    private func editor(_ item: ClipboardItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PlainTextEditor(text: $model.draft, fontSize: UIScale.s(13))
                .id(item.id)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1))
            HStack(spacing: 6) {
                if item.kind == .richText { Text("改过后会变成纯文字") }
                Spacer()
                Text(String(localized: "\(model.draft.count) 个字符"))
            }
            .font(.ks(size: 11)).foregroundStyle(.tertiary)
        }
        .padding(14)
    }

    @ViewBuilder private var preview: some View {
        if let item = model.selected {
            VStack(alignment: .leading, spacing: 10) {
                switch item.kind {
                case .image:
                    if let img = model.thumbnail(item, maxPixel: 1200) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .files:
                    ScrollView { Text(item.text).font(.system(size: UIScale.s(12), design: .monospaced)).textSelection(.enabled).thinScroller() }
                default:
                    ScrollView {
                        Text(String(item.text.prefix(2000)))
                            .font(.ks(size: 13)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .thinScroller()
                    }
                    .background(DoubleClickCatcher { _ = model.beginEdit() })
                }
                HStack(spacing: 6) {
                    if let icon = model.appIcon(item.sourceBundleID) {
                        Image(nsImage: icon).resizable().frame(width: UIScale.s(14), height: UIScale.s(14))
                    }
                    if let app = model.appName(item.sourceBundleID) { Text(app) }
                    Spacer()
                    if item.kind == .text || item.kind == .richText { Text(String(localized: "\(item.text.count) 个字符")) ; Text("·") }
                    Text(Self.relative.localizedString(for: item.lastUsedAt, relativeTo: Date()))
                }
                .font(.ks(size: 11)).foregroundStyle(.tertiary)
            }
            .padding(14)
        }
    }
}

/// 管理剪贴板面板的显示、键盘操作
@MainActor
final class ClipboardPanelController {
    let model: ClipboardPanelModel
    private var panel: FloatingPanel?
    private var keyMonitor: Any?
    private var editingWatch: AnyCancellable?
    /// 测试里换掉：不碰真的剪贴板，也不出声
    var pasteItem: (ClipboardItem, ClipboardStore) -> Void = { Paster.paste($0, store: $1) }
    var beep: () -> Void = { NSSound.beep() }

    init(store: ClipboardStore) { model = ClipboardPanelModel(store: store) }

    func toggle() {
        if let panel, panel.isVisible {
            // 改到一半切去了别的 App：快捷键是回来接着改，不是关掉
            if model.editing != nil { panel.makeKeyAndOrderFront(nil) } else { panel.close() }
            return
        }
        show()
    }

    private func show() {
        model.query = ""
        model.category = .all
        model.selectedID = nil
        model.reload()
        let p = panel ?? makePanel()
        panel = p
        p.showCentered()
        installKeys()
    }

    func makePanel() -> FloatingPanel {
        // 和启动器一样：无边框、深色毛玻璃、圆角（带标题栏的窗口顶上会空出一条）
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: UIScale.s(760), height: UIScale.s(460)), closesOnResignKey: true, borderless: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.contentView = NSHostingView(rootView: ClipboardPanelView(model: model))
        p.onClose = { [weak self] in
            self?.removeKeys()
            self?.model.cancelEdit()
        }
        // 改的时候可以去别的 App 看一眼、复制点东西，窗口不关
        editingWatch = model.$editing.sink { [weak p] in p?.closesOnResignKey = $0 == nil }
        return p
    }

    private func installKeys() {
        removeKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// 处理了返回 true（吞掉这个按键）
    func handle(_ event: NSEvent) -> Bool {
        // 输入法正在拼字时（拼音搜索），回车 / esc / 方向键都交给输入法
        if let tv = panel?.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
        let cmd = event.modifierFlags.contains(.command)
        if model.editing != nil { return handleEditing(event, cmd: cmd) }
        switch event.keyCode {
        case 53: panel?.close(); return true // esc
        case 125: model.move(1); return true // ↓
        case 126: model.move(-1); return true // ↑
        case 48 where !cmd: // Tab / ⇧Tab
            model.category = model.category.next(event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        case 36, 76: // ↩
            if let item = model.selected { paste(item) }
            return true
        case 51 where cmd: // ⌘⌫
            if let item = model.selected { try? model.store.delete(item.id); model.reload() }
            return true
        default: break
        }
        guard cmd, let chars = event.charactersIgnoringModifiers else { return false }
        if chars == "c", let item = model.selected {
            Paster.write(item, store: model.store)
            panel?.close()
            return true
        }
        if chars.lowercased() == "e", model.selected != nil {
            if !model.beginEdit() { beep() } // 图片、文件不能改
            return true
        }
        if chars == "t", let item = model.selected {
            panel?.close()
            if let c = ClipboardPin.content(of: item) { ClipboardPin.pin(c) } else { NSSound.beep() }
            return true
        }
        if chars == "p", let item = model.selected {
            try? model.store.setPinned(item.id, !item.pinned)
            model.reload()
            return true
        }
        if let n = Int(chars), (1...9).contains(n), n <= model.items.count {
            paste(model.items[n - 1])
            return true
        }
        return false
    }

    /// 正在改内容：只管保存和取消，其他按键都归输入框
    private func handleEditing(_ event: NSEvent, cmd: Bool) -> Bool {
        if event.keyCode == 53 { model.cancelEdit(); return true } // esc
        guard cmd else { return false }
        let enter = event.keyCode == 36 || event.keyCode == 76
        guard enter || event.charactersIgnoringModifiers?.lowercased() == "s" else { return false }
        guard let saved = model.saveEdit() else { beep(); return true }
        if enter { paste(saved) }
        return true
    }

    private func paste(_ item: ClipboardItem) {
        panel?.close()
        pasteItem(item, model.store)
    }
}
