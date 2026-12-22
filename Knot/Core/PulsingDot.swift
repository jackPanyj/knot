import AppKit
import SwiftUI

/// 一明一暗的小圆点（录屏、双语字幕的红点）。动画交给 Core Animation，由系统的渲染进程画：
/// 用 SwiftUI 的 repeatForever 会让整个窗口每帧重算，占 20% 左右的 CPU，窗口藏起来也不停
struct PulsingDot: NSViewRepresentable {
    var color: NSColor
    var pulsing = true
    /// 从全亮到最暗要几秒
    var duration: TimeInterval = 0.9

    func makeNSView(context: Context) -> PulsingDotView { PulsingDotView() }

    func updateNSView(_ v: PulsingDotView, context: Context) {
        v.update(color: color, pulsing: pulsing, duration: duration)
    }
}

final class PulsingDotView: NSView {
    static let animationKey = "pulse"
    private let dot = CALayer()
    private var pulsing = false
    private var duration: TimeInterval = 0.9
    var isPulsing: Bool { dot.animation(forKey: Self.animationKey) != nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(dot)
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(color: NSColor, pulsing: Bool, duration: TimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.backgroundColor = color.cgColor
        CATransaction.commit()
        self.pulsing = pulsing
        self.duration = duration
        applyPulse()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.frame = bounds
        dot.cornerRadius = min(bounds.width, bounds.height) / 2
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyPulse()
    }

    private func applyPulse() {
        guard pulsing, window != nil else { dot.removeAnimation(forKey: Self.animationKey); return }
        guard !isPulsing else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1
        a.toValue = 0.35
        a.duration = duration
        a.autoreverses = true
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        dot.add(a, forKey: Self.animationKey)
    }
}
