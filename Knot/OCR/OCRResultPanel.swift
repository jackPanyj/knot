import AppKit
import SwiftUI

/// 识别出的文字：可以改、复制，或者直接拿去翻译；找到的链接、二维码在上面，可以打开或复制
@MainActor
final class OCRResultPanel {
    static let shared = OCRResultPanel()
    private var panel: FloatingPanel?
    private let model = Model()
    var onTranslate: ((String) -> Void)?
    /// 两步验证的二维码：加进两步验证
    var onAddOTP: ((String) -> Void)?

    final class Model: ObservableObject {
        @Published var text = ""
        @Published var findings: [Finding] = []
        @Published var title = ""
    }

    /// 只找到链接或二维码、没有文字：窗口缩到正好放下这几行；否则 300 高，放得下文字和按钮
    static func contentHeight(text: String, findings: [Finding]) -> CGFloat {
        guard text.isEmpty, !findings.isEmpty else { return 300 }
        let rows = findings.count > 3 ? 118 : CGFloat(findings.count) * 33
        return 28 + 4 + 20 + 8 + rows + 12   // 标题栏、上边距、标题行、间距、几行、下边距
    }

    func show(_ text: String, findings: [Finding] = [], title: String = String(localized: "识别结果")) {
        model.text = text
        model.findings = findings
        model.title = title
        let p = panel ?? make()
        panel = p
        p.setContentSize(NSSize(width: max(p.frame.width, 420), height: Self.contentHeight(text: text, findings: findings)))
        p.showNearMouse()
    }

    private func make() -> FloatingPanel {
        let p = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 300), closesOnResignKey: false)
        p.minSize = NSSize(width: 300, height: 90)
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
        }, open: { [weak self] url in
            self?.panel?.close()
            NSWorkspace.shared.open(url)
        }, copyFinding: { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            ScriptAlert.show(String(localized: "已复制"))
        }, addOTP: { [weak self] text in
            self?.panel?.close()
            self?.onAddOTP?(text)
        }, close: { [weak self] in self?.panel?.close() }))
        return p
    }
}

struct OCRResultView: View {
    @ObservedObject var model: OCRResultPanel.Model
    var copy: () -> Void
    var translate: () -> Void
    var open: (URL) -> Void
    var copyFinding: (String) -> Void
    var addOTP: (String) -> Void
    var close: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label(model.title, systemImage: "text.viewfinder").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.borderless).keyboardShortcut(.cancelAction)
            }
            if !model.findings.isEmpty {
                // 超过 3 条就滚动，别把下面的文字挤没了
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(model.findings, id: \.self) { f in findingRow(f) }
                    }
                }
                .frame(maxHeight: model.findings.count > 3 ? 118 : CGFloat(model.findings.count) * 33)
            }
            if model.text.isEmpty {
                // 只找到链接或二维码时不占地方说「没有文字」
                if model.findings.isEmpty {
                    Spacer()
                    Text("没有识别到文字").foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                TextEditor(text: $model.text).font(.system(size: 13)).scrollContentBackground(.hidden)
            }
            if !(model.text.isEmpty && !model.findings.isEmpty) {
                HStack {
                    Spacer()
                    Button("翻译", action: translate).disabled(model.text.isEmpty)
                    Button("复制", action: copy).keyboardShortcut(.defaultAction).disabled(model.text.isEmpty)
                }
            }
        }
        // 窗口标题栏是透明的，系统已经在顶上让出了标题栏的高度，这里只留一点
        .padding(.horizontal, 12).padding(.bottom, 12).padding(.top, 4)
        .background(.regularMaterial)
    }

    /// 两步验证二维码不显示原文（里面有密钥），只显示账号名
    static func otpLabel(_ text: String) -> String {
        guard let a = OTPImport.parse(text).first else { return String(localized: "两步验证二维码") }
        return a.subtitle.isEmpty ? String(localized: "两步验证账号：\(a.title)") : String(localized: "两步验证账号：\(a.title)（\(a.subtitle)）")
    }

    /// 一条链接或二维码：图标、内容，右边「打开」「复制」或「添加到两步验证」
    private func findingRow(_ f: Finding) -> some View {
        HStack(spacing: 8) {
            Image(systemName: f.kind == .link ? "link" : "qrcode").foregroundStyle(.secondary).frame(width: 16)
            Text(f.kind == .otp ? Self.otpLabel(f.text) : f.text)
                .font(.system(size: 12)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer(minLength: 4)
            if f.kind == .otp {
                Button("添加到两步验证") { addOTP(f.text) }
            } else {
                if let url = f.url { Button("打开") { open(url) } }
                Button("复制") { copyFinding(f.text) }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
    }
}
