import AppKit
import SwiftUI

/// 长截图拼好后的结果窗口：可以上下滚动查看；已经复制到剪贴板，这里可以保存、背景美化
@MainActor
final class LongShotWindow: NSWindow {
    private static var open: [LongShotWindow] = []

    static func show(_ image: CGImage, scale: CGFloat, settings: AppSettings) {
        let w = LongShotWindow(image: image, scale: scale, settings: settings)
        open.append(w)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    final class Model: ObservableObject {
        @Published var image: CGImage
        @Published var note: String
        init(image: CGImage, note: String) { self.image = image; self.note = note }
    }

    private let model: Model

    private init(image: CGImage, scale: CGFloat, settings: AppSettings) {
        model = Model(image: image, note: String(localized: "已复制到剪贴板"))
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let pointW = CGFloat(image.width) / scale, pointH = CGFloat(image.height) / scale
        let width = min(max(pointW, 360), 640)
        let height = min(pointH * width / pointW + 52, visible.height * 0.85)
        super.init(contentRect: CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height),
                   styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = String(localized: "长截图")
        isReleasedWhenClosed = false
        let model = self.model
        contentView = NSHostingView(rootView: LongShotView(model: model, scale: scale, save: {
            do {
                let url = try CaptureExporter.save(model.image, to: settings.saveDirectory, at: Date(), scale: scale)
                model.note = String(localized: "已保存到 \(url.deletingLastPathComponent().lastPathComponent)")
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                model.note = String(localized: "保存失败：\(error.localizedDescription)")
            }
        }, beautify: {
            model.image = ImageStyler.beautify(model.image, scale: scale, preset: settings.beautifyPreset)
            CaptureExporter.copy(model.image, scale: scale)
            model.note = String(localized: "已美化并复制")
        }))
    }

    override func close() {
        super.close()
        Self.open.removeAll { $0 === self }
    }
}

private struct LongShotView: View {
    @ObservedObject var model: LongShotWindow.Model
    let scale: CGFloat
    let save: () -> Void
    let beautify: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollView(.vertical) {
                    let img = model.image
                    Image(decorative: img, scale: 1)
                        .resizable()
                        .frame(width: geo.size.width, height: geo.size.width * CGFloat(img.height) / CGFloat(max(img.width, 1)))
                }
            }
            Divider()
            HStack(spacing: 10) {
                Text(model.note).font(.callout).foregroundStyle(.secondary)
                Text(verbatim: "\(model.image.width) × \(model.image.height)").font(.callout.monospacedDigit()).foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "背景美化"), action: beautify)
                Button(String(localized: "保存"), action: save).keyboardShortcut("s")
            }
            .padding(.horizontal, 12).frame(height: 44)
        }
    }
}
