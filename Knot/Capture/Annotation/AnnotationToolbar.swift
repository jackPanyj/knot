import SwiftUI

/// 选区下方的工具条。第一行：工具、撤销重做、输出；选了工具后第二行：颜色、粗细
struct AnnotationToolbar: View {
    @ObservedObject var controller: AnnotationController

    private static let tools: [(Tool, String, String)] = [
        (.rect, "rectangle", String(localized: "矩形")), (.ellipse, "circle", String(localized: "椭圆")), (.arrow, "arrow.up.right", String(localized: "箭头")),
        (.line, "line.diagonal", String(localized: "直线")), (.pen, "pencil.tip", String(localized: "画笔")), (.text, "textformat", String(localized: "文字")),
        (.mosaic, "checkerboard.rectangle", String(localized: "马赛克")), (.highlighter, "highlighter", String(localized: "荧光笔")), (.step, "1.circle", String(localized: "序号")),
    ]

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 2) {
                ForEach(Self.tools, id: \.0) { tool, icon, name in
                    button(icon, name, active: controller.tool == tool) {
                        controller.tool = controller.tool == tool ? nil : tool
                    }
                }
                divider
                button("arrow.uturn.backward", String(localized: "撤销 ⌘Z"), disabled: !controller.model.canUndo) { controller.undo() }
                button("arrow.uturn.forward", String(localized: "重做 ⇧⌘Z"), disabled: !controller.model.canRedo) { controller.redo() }
                divider
                button("pin", String(localized: "钉在屏幕上 ⌘P")) { controller.finish(.pin) }
                button("scroll", String(localized: "长截图：往下滚动拼成一张长图")) { controller.finish(.scroll) }
                button("wand.and.stars", String(localized: "背景美化：加渐变背景，预览后复制 / 保存 / 钉住")) { controller.finish(.beautify) }
                button("text.viewfinder", String(localized: "识别文字")) { controller.finish(.ocr) }
                button("qrcode.viewfinder", String(localized: "识别二维码")) { controller.finish(.scanQR) }
                button("character.bubble", String(localized: "翻译")) { controller.finish(.translate) }
                button("square.and.arrow.down", String(localized: "保存 ⌘S")) { controller.finish(.save) }
                divider
                button("xmark", String(localized: "取消 esc")) { controller.session.cancel() }
                button("checkmark", String(localized: "复制 ↩"), tint: .green) { controller.finish(.copy) }
            }
            if controller.tool != nil, controller.tool != .mosaic {
                HStack(spacing: 6) {
                    ForEach(Width.allCases, id: \.self) { w in
                        Button { controller.width = w } label: {
                            Circle().fill(Color.white).frame(width: w.rawValue + 3, height: w.rawValue + 3)
                                .frame(width: 22, height: 22)
                                .background(RoundedRectangle(cornerRadius: 4).fill(controller.width == w ? Color.white.opacity(0.2) : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                    divider
                    ForEach(RGBA.palette, id: \.self) { c in
                        Button { controller.color = c } label: {
                            Circle().fill(Color(cgColor: c.cgColor)).frame(width: 16, height: 16)
                                .overlay(Circle().stroke(Color.white, lineWidth: controller.color == c ? 2 : 0.5))
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.12).opacity(0.95)))
        .environment(\.colorScheme, .dark)
        .fixedSize()
        .coordinateSpace(name: "bar")
        .onPreferenceChange(ButtonFrames.self) { frames in
            MainActor.assumeIsolated { controller.buttonFrames = frames }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.2)).frame(width: 1, height: 18).padding(.horizontal, 3)
    }

    private func button(_ icon: String, _ help: String, active: Bool = false, disabled: Bool = false,
                        tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : tint.opacity(disabled ? 0.3 : 0.9))
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 5).fill(active ? Color.white.opacity(0.15) : .clear))
                // 整个方块都能点：不加的话只有图标笔画能点中，点到边上会穿到下面的遮罩
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .background(GeometryReader { g in Color.clear.preference(key: ButtonFrames.self, value: [help: g.frame(in: .named("bar"))]) })
        .onHover { controller.hover(help, inside: $0) }
    }
}

/// 工具条的宿主视图。遮罩窗口不一定是 key window，第一下点击也要直接生效
final class ToolbarHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ButtonFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// 悬停提示的样子：深色小标签，和工具条同一套配色
struct ToolbarTipLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.08).opacity(0.95)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
            .fixedSize()
    }
}
