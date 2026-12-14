import AppKit
import SwiftUI

/// 录制时贴在录制区域旁边的小胶囊：● 计时 │ ■ 停止 │ 🗑 丢弃。可以拖走；开录时把它排除在画面外，不会录进去
@MainActor
final class RecordingControlBar: NSPanel {
    final class Model: ObservableObject {
        @Published var elapsed = "0:00"
        @Published var paused = false
    }

    let model = Model()

    init(selection: CGRect, onStop: @escaping () -> Void, onDiscard: @escaping () -> Void,
         onTogglePause: @escaping () -> Void = {}, onRestart: @escaping () -> Void = {}) {
        let host = NSHostingView(rootView: BarView(model: model, stop: onStop, discard: onDiscard, togglePause: onTogglePause, restart: onRestart))
        let size = host.fittingSize
        let visible = NSScreen.screens.first { $0.frame.intersects(selection) }?.visibleFrame ?? NSScreen.main?.visibleFrame ?? selection
        super.init(contentRect: CGRect(origin: Self.origin(size: size, selection: selection, visibleFrame: visible), size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .screenSaver
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        appearance = NSAppearance(named: .darkAqua)
        contentView = host
    }

    /// 区域正下方居中（留 10pt）；下面放不下放上面；都放不下（全屏）放区域里靠底部；横向夹在屏幕内
    nonisolated static func origin(size: CGSize, selection: CGRect, visibleFrame vf: CGRect) -> CGPoint {
        let x = min(max(selection.midX - size.width / 2, vf.minX + 8), vf.maxX - size.width - 8)
        let below = selection.minY - 10 - size.height
        if below >= vf.minY { return CGPoint(x: x, y: below) }
        let above = selection.maxY + 10
        if above + size.height <= vf.maxY { return CGPoint(x: x, y: above) }
        return CGPoint(x: x, y: max(selection.minY, vf.minY) + 24)
    }

    private struct BarView: View {
        @ObservedObject var model: Model
        let stop: () -> Void
        let discard: () -> Void
        let togglePause: () -> Void
        let restart: () -> Void
        @State private var blink = false

        var body: some View {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle().fill(model.paused ? Color.orange : Color.red).frame(width: 8, height: 8)
                        .opacity(model.paused ? 1 : (blink ? 0.35 : 1))
                        .animation(.easeInOut(duration: 0.8).repeatForever(), value: blink)
                    Text(model.paused ? String(localized: "已暂停 \(model.elapsed)") : model.elapsed)
                        .font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundStyle(.white)
                        .frame(minWidth: 92, alignment: .leading)   // 暂停时文字变长，预留宽度
                }
                Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 16)
                roundButton(model.paused ? "play.fill" : "pause.fill", model.paused ? String(localized: "继续") : String(localized: "暂停"), action: togglePause)
                roundButton("arrow.counterclockwise", String(localized: "重录：丢掉这段，同一块区域重新开始"), action: restart)
                Button(action: stop) {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.red).frame(width: 9, height: 9)
                        Text("停止").font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(Capsule().fill(.white.opacity(0.12)))
                }
                .buttonStyle(.plain).help("停止并保存（⌃⌘R）")
                roundButton("trash", String(localized: "丢弃这段录屏"), action: discard)
            }
            .fixedSize()
            .padding(.leading, 12).padding(.trailing, 6).frame(height: 36)
            .background(Capsule().fill(.black.opacity(0.78)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
            .onAppear { blink = true }
        }

        private func roundButton(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    .frame(width: 24, height: 24).background(Circle().fill(.white.opacity(0.08)))
            }
            .buttonStyle(.plain).help(help)
        }
    }
}
