import AppKit

/// 把截图钉在屏幕最上层：可拖动，滚轮缩放 25%～400%，双击或 esc 关闭；右键有复制、保存、半透明、关闭全部
@MainActor
final class PinWindow: NSPanel {
    private static var open: [PinWindow] = []
    /// 右键「保存」存到哪（App 启动时设成设置里的截图目录）
    static var saveDirectory: () -> URL = { FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0] }
    static var openCount: Int { open.count }
    static var last: PinWindow? { open.last }

    private let baseSize: NSSize
    private let image: CGImage
    private let scale: CGFloat
    private var zoom: CGFloat = 1
    /// 右上角的关闭按钮，鼠标移到钉图上才出现
    let closeButton = NSButton()

    static func pin(_ image: CGImage, scale: CGFloat, at frame: CGRect) {
        let w = PinWindow(image: image, scale: scale, frame: frame)
        open.append(w)
        w.orderFrontRegardless()
        w.makeKey()
    }

    static func closeAll() {
        for w in open { w.close() }
    }

    private init(image: CGImage, scale: CGFloat, frame: CGRect) {
        baseSize = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        self.image = image
        self.scale = scale
        super.init(contentRect: CGRect(origin: frame.origin, size: baseSize),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isMovableByWindowBackground = true
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PinView(frame: CGRect(origin: .zero, size: baseSize))
        view.wantsLayer = true
        view.layer?.contents = image
        view.layer?.contentsGravity = .resize
        view.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.6).cgColor
        view.layer?.borderWidth = 1
        view.autoresizingMask = [.width, .height]
        contentView = view
        view.menu = contextMenu()
        view.onHover = { [weak self] in self?.setHovering($0) }

        let symbol = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: String(localized: "取消钉住"))?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold).applying(.init(paletteColors: [.white, NSColor.black.withAlphaComponent(0.6)])))
        closeButton.image = symbol
        closeButton.isBordered = false
        closeButton.imagePosition = .imageOnly
        closeButton.toolTip = String(localized: "取消钉住（双击或 esc 也行）")
        closeButton.target = self
        closeButton.action = #selector(closeAction)
        closeButton.isHidden = true
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            closeButton.widthAnchor.constraint(equalToConstant: 20),
            closeButton.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    func setHovering(_ on: Bool) { closeButton.isHidden = !on }

    func contextMenu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ sel: Selector, _ key: String = "") {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            item.target = self
            m.addItem(item)
        }
        add(String(localized: "复制"), #selector(copyImage), "c")
        add(String(localized: "保存"), #selector(saveImage), "s")
        m.addItem(.separator())
        add(String(localized: "原始大小"), #selector(resetZoom), "0")
        add(String(localized: "半透明"), #selector(translucentAction))
        m.addItem(.separator())
        add(String(localized: "关闭"), #selector(closeAction))
        add(String(localized: "关闭全部钉图"), #selector(closeAllAction))
        return m
    }

    @objc private func copyImage() { CaptureExporter.copy(image, scale: scale) }

    @objc private func saveImage() {
        do {
            _ = try CaptureExporter.save(image, to: Self.saveDirectory(), at: Date(), scale: scale)
        } catch {
            NSLog("Knot: pin save failed: \(error)")
        }
    }

    @objc private func resetZoom() { setZoom(1) }
    @objc private func translucentAction() { toggleTranslucent() }
    @objc private func closeAction() { close() }
    @objc private func closeAllAction() { Self.closeAll() }

    /// 半透明（方便对照着下面的内容）和不透明之间切换
    func toggleTranslucent() {
        alphaValue = alphaValue < 1 ? 1 : 0.5
        contentView?.menu?.item(withTitle: String(localized: "半透明"))?.state = alphaValue < 1 ? .on : .off
    }

    override var canBecomeKey: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 200 : event.scrollingDeltaY / 20
        setZoom(zoom * (1 + delta))
    }

    override func magnify(with event: NSEvent) { setZoom(zoom * (1 + event.magnification)) }

    private func setZoom(_ z: CGFloat) {
        zoom = min(max(z, 0.25), 4)
        let size = NSSize(width: baseSize.width * zoom, height: baseSize.height * zoom)
        // 以左上角为基准缩放
        setFrame(CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { close(); return }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close(); return }
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": copyImage(); return
            case "s": saveImage(); return
            case "0": resetZoom(); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        super.close()
        Self.open.removeAll { $0 === self }
    }
}

private final class PinView: NSView {
    var onHover: (Bool) -> Void = { _ in }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
}
