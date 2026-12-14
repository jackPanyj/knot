import AppKit
import SwiftUI
import ImageIO

/// 剪贴板历史面板的数据
@MainActor
final class ClipboardPanelModel: ObservableObject {
    @Published var query = "" { didSet { reload() } }
    @Published var items: [ClipboardItem] = []
    @Published var selectedID: Int64?
    let store: ClipboardStore
    private var thumbs: [Int64: NSImage] = [:]

    init(store: ClipboardStore) { self.store = store }

    func reload() {
        items = (try? store.items(matching: query, limit: 300)) ?? []
        if selectedID == nil || !items.contains(where: { $0.id == selectedID }) { selectedID = items.first?.id }
    }

    var selected: ClipboardItem? { items.first { $0.id == selectedID } }

    func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        let idx = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[min(max(idx + delta, 0), items.count - 1)].id
    }

    func thumbnail(_ item: ClipboardItem, maxPixel: Int) -> NSImage? {
        if maxPixel <= 96, let t = thumbs[item.id] { return t }
        guard let path = item.payloadPath,
              let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        if maxPixel <= 96 { thumbs[item.id] = img }
        return img
    }
}

struct ClipboardPanelView: View {
    @ObservedObject var model: ClipboardPanelModel
    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f
    }()
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "doc.on.clipboard").foregroundStyle(.secondary)
                TextField("搜索剪贴板历史", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchFocused)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            if model.items.isEmpty {
                Spacer()
                Text(model.query.isEmpty ? String(localized: "还没有记录") : String(localized: "没有匹配的记录")).foregroundStyle(.secondary)
                Spacer()
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 300)
                    Divider()
                    preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            Text("↩ 粘贴   ⌘C 复制   ⌘T 贴到屏幕   ⌘1~9 快速粘贴   ⌘P 置顶   ⌘⌫ 删除   esc 关闭")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.vertical, 6)
        }
        .background(.regularMaterial)
        .onAppear { searchFocused = true }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        row(item, index: index)
                            .id(item.id)
                            .onTapGesture { model.selectedID = item.id }
                    }
                }
                .padding(6)
                .thinScroller()
            }
            .onChange(of: model.selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ item: ClipboardItem, index: Int) -> some View {
        HStack(spacing: 8) {
            Group {
                switch item.kind {
                case .image:
                    if let t = model.thumbnail(item, maxPixel: 64) {
                        Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                    } else { Image(systemName: "photo") }
                case .files: Image(systemName: "doc")
                case .richText: Image(systemName: "textformat")
                case .text: Image(systemName: "text.alignleft")
                }
            }
            .frame(width: 22, height: 22)
            .foregroundStyle(.secondary)
            Text(title(item)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if item.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.orange) }
            if index < 9 { Text("⌘\(index + 1)").font(.system(size: 10)).foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(item.id == model.selectedID ? Color.accentColor.opacity(0.25) : .clear))
        .contentShape(Rectangle())
    }

    private func title(_ item: ClipboardItem) -> String {
        switch item.kind {
        case .image: String(localized: "图片")
        case .files: item.fileURLs.map(\.lastPathComponent).joined(separator: ", ")
        default: item.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        }
    }

    @ViewBuilder private var preview: some View {
        if let item = model.selected {
            VStack(alignment: .leading, spacing: 8) {
                switch item.kind {
                case .image:
                    if let img = model.thumbnail(item, maxPixel: 1200) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .files:
                    ScrollView { Text(item.text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).thinScroller() }
                default:
                    ScrollView {
                        Text(String(item.text.prefix(2000)))
                            .font(.system(size: 13)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .thinScroller()
                    }
                }
                Divider()
                HStack {
                    if let src = item.sourceBundleID,
                       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: src) {
                        Text(url.deletingPathExtension().lastPathComponent)
                    }
                    Spacer()
                    Text(Self.relative.localizedString(for: item.lastUsedAt, relativeTo: Date()))
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }
}

/// 管理剪贴板面板的显示、键盘操作
@MainActor
final class ClipboardPanelController {
    private let model: ClipboardPanelModel
    private var panel: FloatingPanel?
    private var keyMonitor: Any?

    init(store: ClipboardStore) { model = ClipboardPanelModel(store: store) }

    func toggle() {
        if let panel, panel.isVisible { panel.close(); return }
        show()
    }

    private func show() {
        model.query = ""
        model.selectedID = nil
        model.reload()
        let p = panel ?? makePanel()
        panel = p
        p.showCentered()
        installKeys()
    }

    private func makePanel() -> FloatingPanel {
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 720, height: 440), closesOnResignKey: true)
        p.contentView = NSHostingView(rootView: ClipboardPanelView(model: model))
        p.onClose = { [weak self] in self?.removeKeys() }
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
    private func handle(_ event: NSEvent) -> Bool {
        // 输入法正在拼字时（拼音搜索），回车 / esc / 方向键都交给输入法
        if let tv = panel?.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
        let cmd = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 53: panel?.close(); return true // esc
        case 125: model.move(1); return true // ↓
        case 126: model.move(-1); return true // ↑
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

    private func paste(_ item: ClipboardItem) {
        panel?.close()
        Paster.paste(item, store: model.store)
    }
}
