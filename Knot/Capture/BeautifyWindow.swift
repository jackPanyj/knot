import AppKit
import SwiftUI

/// 背景美化的预览：换渐变即时看效果，满意再复制 / 保存 / 钉住；选过的渐变记住，下次默认用它
@MainActor
final class BeautifyModel: ObservableObject {
    let source: CGImage
    let scale: CGFloat
    private let settings: AppSettings
    @Published private(set) var preset: BeautifyPreset
    @Published private(set) var image: CGImage
    @Published var note = ""

    init(source: CGImage, scale: CGFloat, settings: AppSettings) {
        self.source = source
        self.scale = scale
        self.settings = settings
        preset = settings.beautifyPreset
        image = ImageStyler.beautify(source, scale: scale, preset: settings.beautifyPreset)
    }

    func select(_ p: BeautifyPreset) {
        guard p != preset else { return }
        preset = p
        settings.beautifyPreset = p
        image = ImageStyler.beautify(source, scale: scale, preset: p)
        note = ""
    }
}

@MainActor
final class BeautifyWindow: NSWindow {
    private static var open: [BeautifyWindow] = []

    static func show(_ image: CGImage, scale: CGFloat, settings: AppSettings) {
        let w = BeautifyWindow(model: BeautifyModel(source: image, scale: scale, settings: settings), settings: settings)
        open.append(w)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private init(model: BeautifyModel, settings: AppSettings) {
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let pw = CGFloat(model.image.width) / model.scale, ph = CGFloat(model.image.height) / model.scale
        let k = min(1, 640 / pw, (visible.height * 0.6) / ph)
        let size = CGSize(width: max(pw * k, 460) + 32, height: ph * k + 130)
        super.init(contentRect: CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height),
                   styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        title = String(localized: "背景美化")
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: BeautifyView(model: model, copy: { [weak self] in
            CaptureExporter.copy(model.image, scale: model.scale)
            self?.close()
        }, save: {
            do {
                let url = try CaptureExporter.save(model.image, to: settings.saveDirectory, at: Date(), scale: model.scale)
                model.note = String(localized: "已保存到 \(url.deletingLastPathComponent().lastPathComponent)")
            } catch {
                model.note = String(localized: "保存失败：\(error.localizedDescription)")
            }
        }, pin: { [weak self] in
            let s = CGSize(width: CGFloat(model.image.width) / model.scale, height: CGFloat(model.image.height) / model.scale)
            let m = NSEvent.mouseLocation
            PinWindow.pin(model.image, scale: model.scale, at: CGRect(origin: CGPoint(x: m.x - s.width / 2, y: m.y - s.height / 2), size: s))
            self?.close()
        }))
    }

    override func close() {
        super.close()
        Self.open.removeAll { $0 === self }
    }
}

struct BeautifyView: View {
    @ObservedObject var model: BeautifyModel
    let copy: () -> Void
    let save: () -> Void
    let pin: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(decorative: model.image, scale: model.scale)
                .resizable().aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) {
                ForEach(BeautifyPreset.allCases) { p in
                    Button { model.select(p) } label: {
                        Image(nsImage: BeautifyPreset.swatch(p))
                            .padding(3)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(p == model.preset ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .help(p.title)
                }
                Spacer()
                if !model.note.isEmpty { Text(model.note).font(.callout).foregroundStyle(.secondary) }
                Button(String(localized: "钉到屏幕"), action: pin)
                Button(String(localized: "保存"), action: save).keyboardShortcut("s")
                Button(String(localized: "复制"), action: copy).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16).padding(.top, 20)
    }
}
