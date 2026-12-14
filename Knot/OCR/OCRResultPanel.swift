import AppKit
import SwiftUI

/// 识别出的文字：可以改、复制，或者直接拿去翻译
@MainActor
final class OCRResultPanel {
    static let shared = OCRResultPanel()
    private var panel: FloatingPanel?
    private let model = Model()
    var onTranslate: ((String) -> Void)?

    final class Model: ObservableObject { @Published var text = "" }

    func show(_ text: String) {
        model.text = text
        let p = panel ?? make()
        panel = p
        p.showNearMouse()
    }

    private func make() -> FloatingPanel {
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 300), closesOnResignKey: false)
        p.minSize = NSSize(width: 300, height: 180)
        p.contentView = NSHostingView(rootView: OCRResultView(model: model, copy: { [weak self] in
            guard let self else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(self.model.text, forType: .string)
            self.panel?.close()
        }, translate: { [weak self] in
            guard let self else { return }
            let text = self.model.text
            self.panel?.close()
            self.onTranslate?(text)
        }, close: { [weak self] in self?.panel?.close() }))
        return p
    }
}

private struct OCRResultView: View {
    @ObservedObject var model: OCRResultPanel.Model
    var copy: () -> Void
    var translate: () -> Void
    var close: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label("识别结果", systemImage: "text.viewfinder").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.borderless).keyboardShortcut(.cancelAction)
            }
            if model.text.isEmpty {
                Spacer()
                Text("没有识别到文字").foregroundStyle(.secondary)
                Spacer()
            } else {
                TextEditor(text: $model.text).font(.system(size: 13)).scrollContentBackground(.hidden)
            }
            HStack {
                Spacer()
                Button("翻译", action: translate).disabled(model.text.isEmpty)
                Button("复制", action: copy).keyboardShortcut(.defaultAction).disabled(model.text.isEmpty)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 12).padding(.top, 26)
        .background(.regularMaterial)
    }
}
