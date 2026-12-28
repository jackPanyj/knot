import AppKit
import SwiftUI

/// 无边框窗口的边缘：哪条边或哪个角
struct ResizeEdge: OptionSet, Hashable {
    let rawValue: Int
    static let left = ResizeEdge(rawValue: 1)
    static let right = ResizeEdge(rawValue: 2)
    static let top = ResizeEdge(rawValue: 4)
    static let bottom = ResizeEdge(rawValue: 8)
}

enum ResizeGeometry {
    /// point 用视图坐标（原点在左下）；角上的判定区比边宽一些，好抓
    static func edge(at p: CGPoint, in size: CGSize, band: CGFloat = 8, corner: CGFloat = 16) -> ResizeEdge {
        guard p.x >= 0, p.y >= 0, p.x <= size.width, p.y <= size.height else { return [] }
        var e: ResizeEdge = []
        let nearLeft = p.x <= corner, nearRight = p.x >= size.width - corner
        let nearBottom = p.y <= corner, nearTop = p.y >= size.height - corner
        if (nearLeft || nearRight), (nearBottom || nearTop) {
            e.insert(nearLeft ? .left : .right)
            e.insert(nearBottom ? .bottom : .top)
            return e
        }
        if p.x <= band { e.insert(.left) }
        if p.x >= size.width - band { e.insert(.right) }
        if p.y <= band { e.insert(.bottom) }
        if p.y >= size.height - band { e.insert(.top) }
        return e
    }

    /// 拖动后的新窗口位置（屏幕坐标，原点在左下）；缩到最小时对边不动
    static func resized(_ f: CGRect, edge: ResizeEdge, by d: CGVector, min: CGSize) -> CGRect {
        var r = f
        if edge.contains(.right) { r.size.width = max(min.width, f.width + d.dx) }
        if edge.contains(.left) {
            r.size.width = max(min.width, f.width - d.dx)
            r.origin.x = f.maxX - r.width
        }
        if edge.contains(.top) { r.size.height = max(min.height, f.height + d.dy) }
        if edge.contains(.bottom) {
            r.size.height = max(min.height, f.height - d.dy)
            r.origin.y = f.maxY - r.height
        }
        return r
    }

    static func cursor(for e: ResizeEdge) -> NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch e {
            case [.left, .top]: position = .topLeft
            case [.right, .top]: position = .topRight
            case [.left, .bottom]: position = .bottomLeft
            case [.right, .bottom]: position = .bottomRight
            case .left: position = .left
            case .right: position = .right
            case .top: position = .top
            default: position = .bottom
            }
            return NSCursor.frameResize(position: position, directions: .all)
        }
        if e.contains(.left) || e.contains(.right) { return .resizeLeftRight }
        return .resizeUpDown
    }
}

/// 盖在字幕条最上层：只接住边缘那一圈的鼠标，换光标、拖动改大小；中间的点击照常往下传
final class ResizeHandlesView: NSView {
    var minSize = CGSize(width: 300, height: 120)
    var onResizeEnd: () -> Void = {}
    private var dragging: (edge: ResizeEdge, start: NSPoint, frame: NSRect)?
    private var showingResizeCursor = false

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return ResizeGeometry.edge(at: local, in: bounds.size).isEmpty ? nil : self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(at: convert(event.locationInWindow, from: nil)) }

    override func mouseExited(with event: NSEvent) {
        guard dragging == nil, showingResizeCursor else { return }
        showingResizeCursor = false
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let edge = ResizeGeometry.edge(at: convert(event.locationInWindow, from: nil), in: bounds.size)
        guard !edge.isEmpty else { return }
        dragging = (edge, NSEvent.mouseLocation, window.frame)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let d = dragging, let window else { return }
        let now = NSEvent.mouseLocation
        let r = ResizeGeometry.resized(d.frame, edge: d.edge, by: CGVector(dx: now.x - d.start.x, dy: now.y - d.start.y), min: minSize)
        window.setFrame(r, display: true)
        ResizeGeometry.cursor(for: d.edge).set()
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging != nil else { return }
        dragging = nil
        onResizeEnd()
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    private func updateCursor(at p: NSPoint) {
        guard dragging == nil else { return }
        let e = ResizeGeometry.edge(at: p, in: bounds.size)
        if e.isEmpty {
            if showingResizeCursor { showingResizeCursor = false; NSCursor.arrow.set() }
        } else {
            showingResizeCursor = true
            ResizeGeometry.cursor(for: e).set()
        }
    }
}

/// 在字幕条、转换窗口的空白处按住拖（含三指拖移）就移动窗口：滚动区域会吃掉按下事件，系统的「拖背景移动」在那里不起作用
enum WindowDragger {
    /// 测试时换成假的鼠标位置
    @MainActor static var mouseLocation: () -> CGPoint = { NSEvent.mouseLocation }

    static func origin(start: CGPoint, mouseStart: CGPoint, mouseNow: CGPoint) -> CGPoint {
        CGPoint(x: start.x + mouseNow.x - mouseStart.x, y: start.y + mouseNow.y - mouseStart.y)
    }
}

private struct WindowDragModifier: ViewModifier {
    @State private var start: (window: NSWindow, origin: CGPoint, mouse: CGPoint)?

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in
                    if start == nil, let w = NSApp.currentEvent?.window {
                        start = (w, w.frame.origin, WindowDragger.mouseLocation())
                    }
                    guard let s = start else { return }
                    s.window.setFrameOrigin(WindowDragger.origin(start: s.origin, mouseStart: s.mouse, mouseNow: WindowDragger.mouseLocation()))
                }
                .onEnded { _ in
                    if let w = start?.window as? CaptionsPanel { w.saveFrame(usingName: CaptionsPanel.autosaveName) }
                    start = nil
                }
        )
    }
}

extension View {
    func dragsWindow() -> some View { modifier(WindowDragModifier()) }
}
