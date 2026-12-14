import AppKit
import SwiftUI

/// 系统「始终显示滚动条」（或接了鼠标）时，SwiftUI 列表是粗的传统滚动条；我们的面板一律改成细的浮层滚动条
@MainActor
enum ThinScrollers {
    private static let tracked = NSHashTable<NSScrollView>.weakObjects()
    private static var observer: NSObjectProtocol?

    private static var watches: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private static var hideWatches: [ObjectIdentifier: NSKeyValueObservation] = [:]

    static func apply(to sv: NSScrollView) {
        sv.scrollerStyle = .overlay
        sv.autohidesScrollers = true
        // 我们的面板里滚动条始终隐藏（触控板 / 滚轮照常滚）
        sv.hasVerticalScroller = false
        sv.hasHorizontalScroller = false
        tracked.add(sv)
        // SwiftUI 的 ScrollView 会按自己的设置把样式改回去；被改就再改回来
        let key = ObjectIdentifier(sv)
        if watches[key] == nil {
            watches[key] = sv.observe(\.scrollerStyle, options: [.new]) { sv, _ in
                MainActor.assumeIsolated { if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay } }
            }
            hideWatches[key] = sv.observe(\.hasVerticalScroller, options: [.new]) { sv, _ in
                MainActor.assumeIsolated { if sv.hasVerticalScroller { sv.hasVerticalScroller = false } }
            }
        }
        let alive = Set(tracked.allObjects.map(ObjectIdentifier.init))
        watches = watches.filter { alive.contains($0.key) }
        hideWatches = hideWatches.filter { alive.contains($0.key) }
        // 系统改偏好时 AppKit 会把所有滚动视图改回去，跟着再改一次
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                                              object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { tracked.allObjects.forEach { $0.scrollerStyle = .overlay; $0.hasVerticalScroller = false } }
            }
        }
    }

    static func scrollView(near view: NSView) -> NSScrollView? {
        var v = view.superview
        while let cur = v {
            if let sv = cur as? NSScrollView { return sv }
            v = cur.superview
        }
        return nil
    }
}

/// 放在 ScrollView 内容或 List 行的 background 里，把外面那个滚动视图改成细滚动条
private struct ThinScrollerProbe: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let sv = ThinScrollers.scrollView(near: self) else { return }
                ThinScrollers.apply(to: sv)
            }
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ nsView: Probe, context: Context) {}
}

extension View {
    /// 用在 ScrollView 的内容或 List 的行上
    func thinScroller() -> some View { background(ThinScrollerProbe()) }
}
