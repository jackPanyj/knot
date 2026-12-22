import AppKit

/// 遮罩上画的东西：暗色蒙层、选区、窗口高亮、尺寸、放大镜；并把鼠标键盘事件交给 CaptureSession。
/// 不整屏自绘（draw(_:) 会让系统配两块整屏大小的绘制缓冲，关掉后还会留一块）：蒙层、选框、手柄是形状图层，
/// 尺寸标签和放大镜画成小图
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
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setUpLayers()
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
        if let sel = session.selection, let c = session.annotation?.handleCursor(at: CGPoint(x: p.x - sel.minX, y: p.y - sel.minY)) {
            c.nsCursor.set()
            return
        }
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



    // MARK: 图层

    let dimLayer = CAShapeLayer()
    private let hoverFill = CAShapeLayer()
    private let hoverStroke = CAShapeLayer()
    /// 单击选中的窗口单独截的图（无遮挡），盖在选区上
    private let windowLayer = CALayer()
    let selectionLayer = CAShapeLayer()
    private let handlesLayer = CAShapeLayer()
    let sizeLabelLayer = CALayer()
    let magnifierLayer = CALayer()

    private func setUpLayers() {
        guard let root = layer else { return }
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        hoverFill.fillColor = NSColor.systemBlue.withAlphaComponent(0.12).cgColor
        hoverStroke.fillColor = nil
        hoverStroke.strokeColor = NSColor.systemBlue.cgColor
        hoverStroke.lineWidth = 2
        windowLayer.contentsGravity = .resize
        selectionLayer.fillColor = nil
        selectionLayer.strokeColor = NSColor.systemBlue.cgColor
        selectionLayer.lineWidth = 1
        handlesLayer.fillColor = NSColor.white.cgColor
        handlesLayer.strokeColor = NSColor.systemBlue.cgColor
        handlesLayer.lineWidth = 1.5
        for l in [dimLayer, hoverFill, hoverStroke, windowLayer, selectionLayer, handlesLayer, sizeLabelLayer, magnifierLayer] as [CALayer] {
            l.contentsScale = screen.scale
            l.isHidden = true
            root.addSublayer(l)
        }
        dimLayer.isHidden = false
    }

    override var wantsUpdateLayer: Bool { true }

    /// needsDisplay = true 之后系统调这里（不会再调 draw(_:)）
    override func updateLayer() { refreshLayers() }

    /// 按会话当前状态摆图层
    func refreshLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let all: [CALayer] = [dimLayer, hoverFill, hoverStroke, windowLayer, selectionLayer, handlesLayer, sizeLabelLayer, magnifierLayer]
        all.forEach { $0.frame = bounds }
        guard let session else { all.forEach { $0.isHidden = true }; return }
        let onThisScreen = session.selectionScreen?.displayID == screen.displayID
        let selection = onThisScreen ? session.selection.map(local) : nil
        let hover = session.selection == nil ? session.hoverWindow.map { local($0.frame) } : nil

        // 蒙层，选区或悬停窗口处挖空
        let dim = CGMutablePath()
        dim.addRect(bounds)
        if let hole = selection ?? hover { dim.addRect(hole) }
        dimLayer.path = dim
        dimLayer.isHidden = false

        let showHover = hover != nil && selection == nil
        hoverFill.isHidden = !showHover
        hoverStroke.isHidden = !showHover
        if let hover, showHover {
            hoverFill.path = CGPath(rect: hover, transform: nil)
            hoverStroke.path = CGPath(rect: hover.insetBy(dx: 1, dy: 1), transform: nil)
        }

        if let selection {
            windowLayer.isHidden = session.windowImage == nil
            if let img = session.windowImage { windowLayer.frame = selection; windowLayer.contents = img } else { windowLayer.contents = nil }
            selectionLayer.isHidden = false
            selectionLayer.path = CGPath(rect: selection.insetBy(dx: -0.5, dy: -0.5), transform: nil)
            var drawing = false
            if case .drawing = session.phase { drawing = true }
            let showHandles = session.mode == .annotate && !session.isLocked && !drawing
            handlesLayer.isHidden = !showHandles
            if showHandles {
                let path = CGMutablePath()
                for (_, p) in SelectionGeometry.handlePoints(selection) { path.addEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)) }
                handlesLayer.path = path
            }
            let text = "\(Int((selection.width * screen.scale).rounded())) × \(Int((selection.height * screen.scale).rounded()))"
            let box = labelBox(text, at: CGPoint(x: selection.minX, y: selection.maxY + 6))
            show(sizeLabelLayer, in: box) { self.drawLabel(text, in: box) }
        } else {
            [windowLayer, selectionLayer, handlesLayer, sizeLabelLayer].forEach { $0.isHidden = true }
            windowLayer.contents = nil
        }

        var magnify = false
        switch session.phase {
        case .idle, .pressing, .drawing, .resizing: magnify = screen.frame.contains(session.mouse)
        default: break
        }
        if magnify, let m = magnifier(at: local(session.mouse), mouse: session.mouse) {
            show(magnifierLayer, in: m.rect) { m.draw() }
        } else {
            magnifierLayer.isHidden = true
            magnifierLayer.contents = nil
        }
    }

    /// 在 rect（视图坐标）这么大的小图上画，放进图层；画的代码照样用视图坐标
    private func show(_ l: CALayer, in rect: CGRect, draw: () -> Void) {
        let r = rect.integral
        let scale = screen.scale
        guard r.width > 0, r.height > 0,
              let ctx = CGContext(data: nil, width: Int(r.width * scale), height: Int(r.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            l.isHidden = true; return
        }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        l.contents = ctx.makeImage()
        l.frame = r
        l.isHidden = false
    }

    private static let labelAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white]

    /// 标签框：默认放在 p 上方，出了屏幕顶就放到下面；左右不出屏
    private func labelBox(_ text: String, at p: CGPoint) -> CGRect {
        let size = (text as NSString).size(withAttributes: Self.labelAttrs)
        var box = CGRect(x: p.x, y: p.y, width: size.width + 12, height: size.height + 6)
        if box.maxY > bounds.maxY { box.origin.y = p.y - box.height - 12 }
        box.origin.x = min(max(box.minX, bounds.minX + 2), bounds.maxX - box.width - 2)
        return box
    }

    private func drawLabel(_ text: String, in box: CGRect) {
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: Self.labelAttrs)
    }

    /// 靠近屏幕边时只裁得到一部分：画在框里对应的位置，中心格还是鼠标下的像素（图的 y 朝下，框的 y 朝上）
    nonisolated static func magnifiedRect(crop: CGRect, src: CGRect, box: CGRect, zoom: CGFloat) -> CGRect {
        CGRect(x: box.minX + (crop.minX - src.minX) * zoom, y: box.minY + (src.maxY - crop.maxY) * zoom, width: crop.width * zoom, height: crop.height * zoom)
    }

    /// 鼠标旁的放大镜：15×15 像素放大 8 倍，带网格、中心像素框、坐标和颜色。返回要画的范围和画法
    private func magnifier(at p: CGPoint, mouse: CGPoint) -> (rect: CGRect, draw: () -> Void)? {
        let px = 15, zoom: CGFloat = 8
        let side = CGFloat(px) * zoom
        let cx = Int((p.x * screen.scale).rounded(.down))
        let cy = Int(((bounds.height - p.y) * screen.scale).rounded(.down))
        let src = CGRect(x: cx - px / 2, y: cy - px / 2, width: px, height: px)
        guard let image = frozenImage else { return nil }
        let part = src.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let crop = image.cropping(to: part) else { return nil }

        var origin = CGPoint(x: p.x + 20, y: p.y - 20 - side)
        if origin.x + side > bounds.maxX { origin.x = p.x - 20 - side }
        if origin.y < bounds.minY + 30 { origin.y = p.y + 20 }
        let box = CGRect(origin: origin, size: CGSize(width: side, height: side))
        let gx = Int(mouse.x.rounded(.down)), gy = Int(mouse.y.rounded(.down))
        let text = "\(gx), \(gy)  \(hexColor(atPixel: CGPoint(x: cx, y: cy)))"
        let label = labelBox(text, at: CGPoint(x: box.minX, y: box.minY - 24))
        let draw = {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: 6, cornerHeight: 6, transform: nil))
            ctx.clip()
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fill(box)
            ctx.interpolationQuality = .none
            ctx.draw(crop, in: Self.magnifiedRect(crop: part, src: src, box: box, zoom: zoom))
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
            self.drawLabel(text, in: label)
        }
        return (box.union(label).insetBy(dx: -1, dy: -1), draw)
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
