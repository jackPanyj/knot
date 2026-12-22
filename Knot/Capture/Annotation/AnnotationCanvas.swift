import AppKit

/// 文字标注的输入框：⌘↩ 或 esc 结束输入；输入法拼字时不拦
final class AnnotationTextView: NSTextView {
    var onCommit: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), event.keyCode == 53 || ((event.keyCode == 36 || event.keyCode == 76) && event.modifierFlags.contains(.command)) {
            onCommit?()
            return
        }
        super.keyDown(with: event)
    }
    override func cancelOperation(_ sender: Any?) { onCommit?() }
    override func didChangeText() {
        super.didChangeText()
        sizeToFitText()
    }
    func sizeToFitText() {
        guard let lm = layoutManager, let tc = textContainer else { return }
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc).size
        let top = frame.maxY
        let size = NSSize(width: max(used.width + 12, 40), height: max(used.height + 4, 20))
        setFrameSize(size)
        setFrameOrigin(NSPoint(x: frame.minX, y: top - size.height))
    }
}

/// 盖在选区上的画布：显示标注、处理画图的鼠标操作
final class AnnotationCanvas: NSView {
    private unowned let controller: AnnotationController

    @MainActor
    init(controller: AnnotationController) {
        self.controller = controller
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 没选工具时，鼠标交给下面的遮罩（拖动、调整选区）
    override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        if result === self, MainActor.assumeIsolated({ controller.tool == nil }) { return nil }
        return result
    }

    private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    @MainActor override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2, controller.editingText == nil { controller.session.complete(); return }
        controller.mouseDown(at: point(e))
    }
    @MainActor override func mouseDragged(with e: NSEvent) { controller.mouseDragged(to: point(e)) }
    @MainActor override func mouseUp(with e: NSEvent) { controller.mouseUp(at: point(e)) }

    @MainActor override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let base = controller.baseImage
        let scale = controller.scale
        for s in controller.model.shapes where s.id != controller.draggingID && s.id != controller.editingID {
            AnnotationRenderer.draw(s, in: ctx, base: base, scale: scale)
        }
        if let p = controller.preview { AnnotationRenderer.draw(p, in: ctx, base: base, scale: scale) }
        if let id = controller.selectedID, let s = (controller.preview?.id == id ? controller.preview : nil) ?? controller.model.shapes.first(where: { $0.id == id }) {
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.stroke(s.bounds.insetBy(dx: -s.width.rawValue - 3, dy: -s.width.rawValue - 3))
        }
    }
}
