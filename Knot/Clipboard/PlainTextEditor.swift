import AppKit
import SwiftUI

/// 改剪贴板文字用的输入框：纯文字，原样输入。
/// 不用 SwiftUI 的 TextEditor：它会按系统设置把直引号换成弯引号、两个减号换成破折号，改代码和命令会出错
struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        /// 单独一个撤销栈：不和搜索框混在一起，收起编辑框时一起清掉
        let undo = UndoManager()
        weak var view: NSTextView?

        init(text: Binding<String>) {
            self.text = text
            super.init()
            // 撤销、重做不会触发 textDidChange，要另外听，不然存下来的是撤销之前的内容
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(sync), name: name, object: undo)
            }
        }
        @objc func sync() { if let view { text.wrappedValue = view.string } }
        func textDidChange(_ n: Notification) { sync() }
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = PlainTextView(frame: .zero)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.drawsBackground = false
        tv.font = .systemFont(ofSize: fontSize)
        tv.textColor = .labelColor
        tv.insertionPointColor = .labelColor
        tv.textContainerInset = NSSize(width: 4, height: 8)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.string = text
        tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        tv.delegate = context.coordinator
        context.coordinator.view = tv

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = tv
        return scroll
    }

    /// 内容只在建的时候放一次：之后以输入框里的为准，不然会打断输入法拼字
    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.text = $text }

    /// 收起后系统可能还引用着这个视图，把文字和撤销记录放掉
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let tv = scroll.documentView as? NSTextView else { return }
        tv.delegate = nil
        coordinator.view = nil
        coordinator.undo.removeAllActions()
        tv.string = ""
    }
}

private final class PlainTextView: NSTextView {
    /// 一出现就能打字
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }
    /// 浮窗按住背景能拖动，在文字上拖应该是选字
    override var mouseDownCanMoveWindow: Bool { false }
}
