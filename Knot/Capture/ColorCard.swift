import AppKit
import SwiftUI

/// 取完颜色弹出的小卡片：色块加四种写法，已经复制的那种打勾，点别的就改复制别的。几秒后自己消失
@MainActor
final class ColorCard {
    static let shared = ColorCard()
    private let model = ColorCardModel()
    private var panel: NSPanel?

    /// 复制并显示在鼠标旁边
    func show(_ colors: [RGBA], format: ColorFormat) {
        model.show(colors, format: format)
        let p = panel ?? make()
        panel = p
        guard let host = p.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize, mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let origin = PanelPlacement.origin(for: size, near: mouse, in: screen?.visibleFrame ?? CGRect(origin: mouse, size: size))
        p.setFrame(CGRect(origin: origin, size: size), display: true)
        p.orderFrontRegardless()
    }

    /// 截图、取色定格屏幕之前也要收起来，免得截进去
    func close() {
        model.stop()
        panel?.orderOut(nil)
    }

    /// 窗口只建一次，之后复用（关掉的窗口不一定会被释放）
    private func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.appearance = NSAppearance(named: .darkAqua)
        p.contentView = ToolbarHostingView(rootView: ColorCardView(model: model))
        model.onExpire = { [weak self] in self?.close() }
        return p
    }
}

@MainActor
final class ColorCardModel: ObservableObject {
    @Published private(set) var colors: [RGBA] = []
    /// 现在剪贴板里是哪种写法
    @Published private(set) var copied: ColorFormat = .hex
    /// 鼠标停在上面不消失，移开重新数
    var hovering = false { didSet { restart() } }
    var write: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    var onExpire: () -> Void = {}
    private let lifetime: Duration
    private var timer: Task<Void, Never>?

    init(lifetime: Duration = .seconds(4)) { self.lifetime = lifetime }

    func show(_ colors: [RGBA], format: ColorFormat) {
        self.colors = colors
        hovering = false
        copy(format)
    }

    func copy(_ format: ColorFormat) {
        copied = format
        write(format.string(colors))
        restart()
    }

    func stop() { timer?.cancel(); timer = nil }

    /// 一行只放得下一个：多个时写第一个，后面注明还有几个（extra）
    func text(_ format: ColorFormat) -> String { colors.first.map { format.string($0) } ?? "" }
    var extra: Int { max(0, colors.count - 1) }

    private func restart() {
        stop()
        guard !hovering, !colors.isEmpty else { return }
        timer = Task { [weak self, lifetime] in
            try? await Task.sleep(for: lifetime)
            guard !Task.isCancelled else { return }
            self?.onExpire()
        }
    }
}

struct ColorCardView: View {
    static let rowHeight: CGFloat = 24, padding: CGFloat = 8
    /// 最多画这么多色块，免得卡片太宽
    private static let maxSwatches = 12
    @ObservedObject var model: ColorCardModel
    @State private var hovered: ColorFormat?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            swatches.padding(.bottom, 6)
            ForEach(ColorFormat.allCases, id: \.self) { row($0) }
        }
        .fixedSize()
        .padding(Self.padding)
        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.14)))
        .onHover { model.hovering = $0 }
    }

    @ViewBuilder private var swatches: some View {
        if model.colors.count == 1 {
            swatch(model.colors[0]).frame(maxWidth: .infinity).frame(height: 30)
        } else {
            HStack(spacing: 4) {
                ForEach(Array(model.colors.prefix(Self.maxSwatches).enumerated()), id: \.offset) { swatch($1).frame(width: 18, height: 18) }
                if model.colors.count > Self.maxSwatches {
                    Text(verbatim: "+\(model.colors.count - Self.maxSwatches)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.leading, 6)
        }
    }

    private func swatch(_ c: RGBA) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(Color(cgColor: c.cgColor))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }

    private func row(_ f: ColorFormat) -> some View {
        Button { model.copy(f) } label: {
            HStack(spacing: 8) {
                Text(verbatim: f.title).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55)).frame(width: 40, alignment: .leading)
                Text(verbatim: model.text(f)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.white)
                if model.extra > 0 { Text(verbatim: "+\(model.extra)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)) }
                Spacer(minLength: 14)
                // 每行都占着这个位置，换的时候宽度不跳
                Text("已复制").font(.system(size: 10, weight: .medium)).foregroundStyle(.green).opacity(model.copied == f ? 1 : 0)
            }
            .padding(.horizontal, 6).frame(height: Self.rowHeight)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(hovered == f ? 0.14 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? f : (hovered == f ? nil : hovered) }
    }
}
