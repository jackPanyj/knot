import AppKit
import SwiftUI

/// 录屏前的倒计时逻辑：3、2、1 后开始；可以跳过（立刻开始）或取消（这次不录）
@MainActor
final class RecordingCountdown {
    enum Outcome: Equatable { case start, cancelled }

    let seconds: Int
    private let sleep: @Sendable (Duration) async -> Void
    private var decided: Outcome?
    private var waiter: Task<Void, Never>?

    init(seconds: Int, sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.seconds = seconds
        self.sleep = sleep
    }

    func run(onTick: (Int) -> Void) async -> Outcome {
        for n in stride(from: seconds, to: 0, by: -1) {
            if let decided { return decided }
            onTick(n)
            if let decided { return decided }
            let t = Task { [sleep] in await sleep(.seconds(1)) }
            waiter = t
            await t.value
        }
        return decided ?? .start
    }

    func skip() {
        if decided == nil { decided = .start }
        waiter?.cancel()
    }

    func cancel() {
        decided = .cancelled
        waiter?.cancel()
    }
}

/// 倒计时的样子：录制区域正中一个深色圆盘，大号数字 + 一圈进度；点一下 / ↩ / 空格跳过，esc 取消。倒计时结束才开始录，所以不会录进去
@MainActor
final class CountdownWindow: NSPanel {
    final class Model: ObservableObject {
        @Published var number = 3
        @Published var progress: Double = 0
    }

    let model = Model()
    var onSkip: (() -> Void)?
    var onCancel: (() -> Void)?

    init(centeredIn rect: CGRect) {
        let size = CGSize(width: 220, height: 220)
        super.init(contentRect: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        appearance = NSAppearance(named: .darkAqua)
        contentView = NSHostingView(rootView: CountdownView(model: model, tap: { [weak self] in self?.onSkip?() }))
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel?()                 // esc
        case 36, 76, 49: onSkip?()           // ↩、小键盘 ↩、空格
        default: super.keyDown(with: event)
        }
    }

    /// 显示某个数字，外圈在这一秒里走满
    func show(_ n: Int, of total: Int) {
        model.number = n
        model.progress = Double(total - n) / Double(total)
        withAnimation(.linear(duration: 1)) { model.progress = Double(total - n + 1) / Double(total) }
    }

    private struct CountdownView: View {
        @ObservedObject var model: Model
        let tap: () -> Void

        var body: some View {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(.black.opacity(0.62))
                    Circle().stroke(Color.white.opacity(0.15), lineWidth: 5).padding(6)
                    Circle().trim(from: 0, to: model.progress)
                        .stroke(Color.red, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(6)
                    Text("\(model.number)")
                        .font(.system(size: 64, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: model.number)
                }
                .frame(width: 140, height: 140)
                .contentShape(Circle())
                .onTapGesture(perform: tap)
                Text("↩ 立即开始 · esc 取消")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(.black.opacity(0.55)))
            }
            .frame(width: 220, height: 220)
        }
    }
}
