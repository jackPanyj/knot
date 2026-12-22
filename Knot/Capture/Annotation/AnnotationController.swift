import AppKit
import SwiftUI

/// 一次截图里的标注：画布 + 工具条 + 撤销栈
@MainActor
final class AnnotationController: ObservableObject {
    unowned let session: CaptureSession
    private weak var overlay: OverlayWindow?
    private lazy var canvas = AnnotationCanvas(controller: self)
    private var toolbar: ToolbarHostingView<AnnotationToolbar>?

    @Published var tool: Tool? { didSet { toolChanged() } }
    @Published var color: RGBA = .red { didSet { restyleSelected() } }
    @Published var width: Width = .medium { didSet { restyleSelected() } }
    @Published private(set) var model = AnnotationModel()
    @Published private(set) var selectedID: UUID?

    /// 正在画或拖动中的那个（还没进撤销栈）
    private(set) var preview: Shape?
    private(set) var draggingID: UUID?
    private var dragStart: CGPoint?
    /// 正在拖选中标注的第几个角（或线的哪一头），以及按下的位置离那个点差多少
    private var resizing: (handle: Int, offset: CGVector)?
    private(set) var editingText: AnnotationTextView?
    /// 正在改的那段文字：输入框盖在上面，画布先不画它
    private(set) var editingID: UUID?

    private var cachedBase: CGImage??
    /// 马赛克预览用的底图；选区变了或窗口截图到了就重新取
    var baseImage: CGImage? {
        if let cached = cachedBase { return cached }
        let image = session.baseImage()
        cachedBase = .some(image)
        return image
    }

    func invalidateBaseImage() {
        cachedBase = nil
        canvas.needsDisplay = true
    }
    var scale: CGFloat { session.selectionScreen?.scale ?? 2 }
    /// 动过工具或画过东西后，选区就锁住
    var hasStarted: Bool { tool != nil || !model.shapes.isEmpty }

    init(session: CaptureSession, overlay: OverlayWindow) {
        self.session = session
        self.overlay = overlay
        overlay.contentView?.addSubview(canvas)
        let bar = ToolbarHostingView(rootView: AnnotationToolbar(controller: self))
        toolbar = bar
        overlay.contentView?.addSubview(bar)
        layout()
    }

    func detach() {
        commitText()
        canvas.removeFromSuperview()
        toolbar?.removeFromSuperview()
        toolbar = nil
        tipView?.removeFromSuperview()
        tipView = nil
    }

    // MARK: 悬停提示
    // 系统的 .help 提示在截图遮罩上显示不出来（遮罩层级比提示高，Knot 也不是前台 App），所以自己画一个

    private var tipView: NSHostingView<ToolbarTipLabel>?
    /// 工具条里每个按钮的位置（SwiftUI 坐标，原点在工具条左上角）
    var buttonFrames: [String: CGRect] = [:]

    func hover(_ text: String, inside: Bool) {
        guard let overlay, let bar = toolbar, let content = overlay.contentView else { return }
        guard inside, let f = buttonFrames[text] else {
            if !inside, tipView?.rootView.text == text { tipView?.isHidden = true }
            return
        }
        let v = tipView ?? NSHostingView(rootView: ToolbarTipLabel(text: text))
        if tipView == nil { content.addSubview(v); tipView = v }
        v.rootView = ToolbarTipLabel(text: text)
        v.layoutSubtreeIfNeeded()
        let size = v.fittingSize
        v.frame = CGRect(origin: Self.tipOrigin(bar: bar.frame, buttonMidX: f.midX, tipSize: size, bounds: content.bounds), size: size)
        v.isHidden = false
    }

    /// 提示的位置：工具条下方 6pt、对准按钮中间；下面放不下就放工具条上方；左右留 4pt 不出屏（AppKit 坐标，y 向上）
    nonisolated static func tipOrigin(bar: CGRect, buttonMidX: CGFloat, tipSize: CGSize, bounds: CGRect) -> CGPoint {
        var x = bar.minX + buttonMidX - tipSize.width / 2
        x = min(max(x, bounds.minX + 4), bounds.maxX - tipSize.width - 4)
        var y = bar.minY - tipSize.height - 6
        if y < bounds.minY + 4 { y = bar.maxY + 6 }
        return CGPoint(x: x, y: y)
    }

    // MARK: 布局

    func layout() {
        guard let overlay, let sel = session.selection else { return }
        let origin = overlay.frozen.frame.origin
        let local = sel.offsetBy(dx: -origin.x, dy: -origin.y)
        if canvas.frame != local { cachedBase = nil }
        canvas.frame = local
        canvas.needsDisplay = true
        guard let bar = toolbar else { return }
        bar.layoutSubtreeIfNeeded()
        let size = bar.fittingSize
        let bounds = overlay.contentView?.bounds ?? .zero
        var x = local.maxX - size.width
        var y = local.minY - size.height - 8
        if y < bounds.minY + 4 { y = local.maxY + 8 }
        if y + size.height > bounds.maxY - 4 { y = local.minY + 8 }
        x = min(max(x, bounds.minX + 4), bounds.maxX - size.width - 4)
        bar.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func toolChanged() {
        commitText()
        selectedID = nil
        session.overlaysNeedDisplay()
        overlay?.makeFirstResponder(canvas)
        // 工具条第二行要等 SwiftUI 刷新后才有新尺寸
        DispatchQueue.main.async { [weak self] in self?.layout() }
    }

    private func restyleSelected() {
        guard let id = selectedID else { return }
        let c = color, w = width
        model.update(id) { $0.color = c; $0.width = w }
        canvas.needsDisplay = true
    }

    // MARK: 鼠标

    func mouseDown(at p: CGPoint) {
        guard let tool else { return }
        if editingText != nil { commitText(); return }
        if let s = selected, let h = s.handleIndex(at: p) {
            resizing = (h, CGVector(dx: s.handles[h].x - p.x, dy: s.handles[h].y - p.y))
            draggingID = s.id
            preview = s
            return
        }
        if tool != .pen, tool != .highlighter, let hit = model.hitTest(p) {
            selectedID = hit
            if model.shapes.first(where: { $0.id == hit })?.tool == .text, tool == .text {
                beginEditing(existing: hit)
                return
            }
            draggingID = hit
            dragStart = p
            preview = model.shapes.first { $0.id == hit }
            canvas.needsDisplay = true
            return
        }
        selectedID = nil
        switch tool {
        case .text:
            beginEditing(at: p)
        case .step:
            model.add(Shape(tool: .step, points: [p], color: color, width: width, stepNumber: model.nextStepNumber))
            objectWillChange.send()
        default:
            preview = Shape(tool: tool, points: [p, p], color: color, width: width)
        }
        canvas.needsDisplay = true
    }

    private var selected: Shape? { selectedID.flatMap { id in model.shapes.first { $0.id == id } } }

    /// 鼠标在选中标注的角（或线的一头）上时用的光标；不在就是 nil
    func handleCursor(at p: CGPoint) -> OverlayCursor? {
        guard tool != nil, editingText == nil, let s = selected, let h = s.handleIndex(at: p) else { return nil }
        return s.handles.count == 4 ? .resize([.topLeft, .topRight, .bottomRight, .bottomLeft][h]) : .move
    }

    func mouseDragged(to raw: CGPoint) {
        let offset = resizing?.offset ?? .zero
        let p = CGPoint(x: min(max(raw.x + offset.dx, 0), canvas.bounds.width), y: min(max(raw.y + offset.dy, 0), canvas.bounds.height))
        if let resizing, let original = selected {
            preview = original.resized(handle: resizing.handle, to: p)
        } else if let id = draggingID, let start = dragStart, let original = model.shapes.first(where: { $0.id == id }) {
            preview = original.moved(by: CGVector(dx: p.x - start.x, dy: p.y - start.y))
        } else if var s = preview {
            if s.tool == .pen || s.tool == .highlighter { s.points.append(p) } else { s.points[1] = p }
            preview = s
        }
        canvas.needsDisplay = true
    }

    func mouseUp(at p: CGPoint) {
        defer { preview = nil; draggingID = nil; dragStart = nil; resizing = nil; canvas.needsDisplay = true }
        if let id = draggingID, let moved = preview, let original = model.shapes.first(where: { $0.id == id }) {
            if moved != original, moved.isVisibleSize || resizing == nil { model.update(id) { $0.points = moved.points } }
            return
        }
        guard let s = preview else { return }
        if s.isVisibleSize { model.add(s) }
    }

    // MARK: 文字

    private func beginEditing(at p: CGPoint) {
        let s = Shape(tool: .text, points: [p], color: color, width: width, text: "")
        startTextView(for: s)
    }

    private func beginEditing(existing id: UUID) {
        guard let s = model.shapes.first(where: { $0.id == id }) else { return }
        editingID = id
        startTextView(for: s)
        canvas.needsDisplay = true
    }

    private func startTextView(for s: Shape) {
        let tv = AnnotationTextView(frame: CGRect(x: s.points[0].x, y: s.points[0].y - 24, width: 60, height: 24))
        tv.drawsBackground = false
        tv.isRichText = false
        tv.font = (AnnotationRenderer.textAttributes(s)[.font] as? NSFont)
        tv.textColor = NSColor(cgColor: s.color.cgColor)
        tv.insertionPointColor = NSColor(cgColor: s.color.cgColor) ?? .white
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: 2000, height: 2000)
        tv.isHorizontallyResizable = true
        tv.wantsLayer = true
        tv.layer?.borderColor = NSColor.white.withAlphaComponent(0.7).cgColor
        tv.layer?.borderWidth = 1
        tv.string = s.text ?? ""
        tv.onCommit = { [weak self] in self?.commitText() }
        tv.sizeToFitText()
        canvas.addSubview(tv)
        overlay?.makeFirstResponder(tv)
        editingText = tv
        if editingID == nil { pendingText = s }
    }

    private var pendingText: Shape?

    func commitText() {
        guard let tv = editingText else { return }
        let text = tv.string.trimmingCharacters(in: .newlines)
        tv.removeFromSuperview()
        editingText = nil
        if let id = editingID {
            if text.isEmpty { model.remove(id) } else { model.update(id) { $0.text = text } }
        } else if var s = pendingText, !text.isEmpty {
            s.text = text
            model.add(s)
        }
        editingID = nil
        pendingText = nil
        overlay?.makeFirstResponder(canvas)
        canvas.needsDisplay = true
    }

    // MARK: 命令

    func undo() { commitText(); model.undo(); selectedID = nil; canvas.needsDisplay = true }
    func redo() { commitText(); model.redo(); selectedID = nil; canvas.needsDisplay = true }

    func deleteSelected() {
        guard let id = selectedID else { return }
        model.remove(id)
        selectedID = nil
        canvas.needsDisplay = true
    }

    func finish(_ action: CaptureAction) {
        commitText()
        session.complete(action: action)
    }

    /// 处理了返回 true
    func handleKey(_ e: NSEvent) -> Bool {
        if editingText != nil { return false }
        let cmd = e.modifierFlags.contains(.command), shift = e.modifierFlags.contains(.shift)
        let ch = e.charactersIgnoringModifiers?.lowercased()
        switch (e.keyCode, cmd) {
        case (51, false), (117, false):
            if selectedID != nil { deleteSelected(); return true }
            return false
        case (36, _), (76, _): finish(.copy); return true
        default: break
        }
        guard cmd, let ch else { return false }
        if ch == "z" { shift ? redo() : undo(); return true }
        guard let action = Self.commandShortcut(ch, shift: shift) else { return false }
        finish(action)
        return true
    }

    /// ⌘ 组合键对应的输出：⌘C 复制、⌘S 保存、⌘P 钉在屏幕上
    nonisolated static func commandShortcut(_ ch: String, shift: Bool) -> CaptureAction? {
        switch ch {
        case "c": .copy
        case "s": .save
        case "p": .pin
        default: nil
        }
    }
}
