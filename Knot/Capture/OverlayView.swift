import AppKit

/// 遮罩上画的东西：暗色蒙层、选区、窗口高亮、尺寸、放大镜；并把鼠标键盘事件交给 CaptureSession
final class OverlayView: NSView {
    /// weak：录屏 / 截图翻译选完区域会话就结束释放了，系统可能还会再画一次遮罩
    private weak var session: CaptureSession?
    /// 只留位置；整屏画面单独放在 frozenImage，关遮罩时放掉（这个视图可能还被系统引用着）
    let screen: ScreenGeometry
    /// 放大镜、取色用的整屏定格画面
    private(set) var frozenImage: CGImage?

    @MainActor
    init(session: CaptureSession, screen: FrozenScreen) {
        self.session = session
        self.screen = screen.geometry
        frozenImage = screen.image
        super.init(frame: .zero)
    }

    /// 关遮罩时调用：放掉整屏画面
    func releaseImage() { frozenImage = nil }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { MainActor.assumeIsolated { updateCursor(at: global(event)) } }

    /// 按位置换光标：边角缩放、选区里移动、其他十字
    @MainActor private func updateCursor(at p: CGPoint) {
        guard let session else { return }
        let dragging: OverlayCursor? = switch session.phase {
        case .moving: .move
        case .resizing(let h): .resize(h)
        case .pressing, .drawing: .crosshair
        case .idle, .selected: nil
        }
        OverlayCursor.kind(at: p, selection: session.selection, locked: session.isLocked, dragging: dragging).nsCursor.set()
    }

    private func global(_ event: NSEvent) -> CGPoint {
        let p = event.locationInWindow
        return CGPoint(x: p.x + screen.frame.minX, y: p.y + screen.frame.minY)
    }

    private func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
    private func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - screen.frame.minX, y: p.y - screen.frame.minY) }

    @MainActor override func mouseMoved(with event: NSEvent) {
        session?.mouseMoved(to: global(event))
        updateCursor(at: global(event))
    }
    @MainActor override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        session?.mouseDown(at: global(event), clickCount: event.clickCount)
        if case .moving = session?.phase { NSCursor.closedHand.set() }
    }
    @MainActor override func mouseDragged(with event: NSEvent) {
        session?.mouseDragged(to: global(event))
        if case .moving = session?.phase { NSCursor.closedHand.set() } else { updateCursor(at: global(event)) }
    }
    @MainActor override func mouseUp(with event: NSEvent) {
        session?.mouseUp(at: global(event))
        updateCursor(at: global(event))
    }
    @MainActor override func rightMouseDown(with event: NSEvent) { session?.cancel() }



    // MARK: 绘制

    @MainActor override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let session else { return }
        let onThisScreen = session.selectionScreen?.displayID == screen.displayID
        let selection = onThisScreen ? session.selection.map(local) : nil
        let hover = session.selection == nil ? session.hoverWindow.map { local($0.frame) } : nil

        // 蒙层，选区或悬停窗口处挖空
        ctx.saveGState()
        ctx.addRect(bounds)
        if let hole = selection ?? hover { ctx.addRect(hole) }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.4).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        if let hover, selection == nil {
            ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.12).cgColor)
            ctx.fill(hover)
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(hover.insetBy(dx: 1, dy: 1))
        }

        if let selection {
            if let windowImage = session.windowImage {
                ctx.draw(windowImage, in: selection)
            }
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(selection.insetBy(dx: -0.5, dy: -0.5))
            if session.mode == .annotate, !session.isLocked {
                if case .drawing = session.phase {} else { drawHandles(ctx, selection) }
            }
            drawSizeLabel(ctx, selection)
        }

        switch session.phase {
        case .idle, .pressing, .drawing, .resizing:
            if screen.frame.contains(session.mouse) { drawMagnifier(ctx, at: local(session.mouse)) }
        default: break
        }
    }

    private func drawHandles(_ ctx: CGContext, _ r: CGRect) {
        for (_, p) in SelectionGeometry.handlePoints(r) {
            let dot = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: dot)
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: dot)
        }
    }

    private func drawSizeLabel(_ ctx: CGContext, _ r: CGRect) {
        let text = "\(Int((r.width * screen.scale).rounded())) × \(Int((r.height * screen.scale).rounded()))"
        drawLabel(text, at: CGPoint(x: r.minX, y: r.maxY + 6), above: true)
    }

    private func drawLabel(_ text: String, at p: CGPoint, above: Bool) {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        var box = CGRect(x: p.x, y: p.y, width: size.width + 12, height: size.height + 6)
        if box.maxY > bounds.maxY { box.origin.y = p.y - box.height - 12 }
        box.origin.x = min(max(box.minX, bounds.minX + 2), bounds.maxX - box.width - 2)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attrs)
    }

    /// 鼠标旁的放大镜：15×15 像素放大 8 倍，带网格、中心像素框、坐标和颜色
    private func drawMagnifier(_ ctx: CGContext, at p: CGPoint) {
        let px = 15, zoom: CGFloat = 8
        let side = CGFloat(px) * zoom
        let cx = Int((p.x * screen.scale).rounded(.down))
        let cy = Int(((bounds.height - p.y) * screen.scale).rounded(.down))
        let src = CGRect(x: cx - px / 2, y: cy - px / 2, width: px, height: px)
        guard let image = frozenImage,
              let crop = image.cropping(to: src.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))) else { return }

        var origin = CGPoint(x: p.x + 20, y: p.y - 20 - side)
        if origin.x + side > bounds.maxX { origin.x = p.x - 20 - side }
        if origin.y < bounds.minY + 30 { origin.y = p.y + 20 }
        let box = CGRect(origin: origin, size: CGSize(width: side, height: side))

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.clip()
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(box)
        ctx.interpolationQuality = .none
        ctx.draw(crop, in: CGRect(x: box.minX, y: box.minY, width: CGFloat(crop.width) * zoom, height: CGFloat(crop.height) * zoom))
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.15).cgColor)
        ctx.setLineWidth(0.5)
        for i in 0...px {
            let o = CGFloat(i) * zoom
            ctx.move(to: CGPoint(x: box.minX + o, y: box.minY)); ctx.addLine(to: CGPoint(x: box.minX + o, y: box.maxY))
            ctx.move(to: CGPoint(x: box.minX, y: box.minY + o)); ctx.addLine(to: CGPoint(x: box.maxX, y: box.minY + o))
        }
        ctx.strokePath()
        ctx.restoreGState()
        let center = CGRect(x: box.minX + CGFloat(px / 2) * zoom, y: box.minY + CGFloat(px / 2) * zoom, width: zoom, height: zoom)
        ctx.setStrokeColor(NSColor.systemRed.cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(center)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.strokePath()

        guard let mouse = session?.mouse else { return }
        let gx = Int(mouse.x.rounded(.down)), gy = Int(mouse.y.rounded(.down))
        drawLabel("\(gx), \(gy)  \(hexColor(atPixel: CGPoint(x: cx, y: cy)))", at: CGPoint(x: box.minX, y: box.minY - 24), above: false)
    }

    private func hexColor(atPixel p: CGPoint) -> String {
        guard let one = frozenImage?.cropping(to: CGRect(x: p.x, y: p.y, width: 1, height: 1)) else { return "" }
        var data = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "" }
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return String(format: "#%02X%02X%02X", data[0], data[1], data[2])
    }
}
