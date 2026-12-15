import AppKit
import SwiftUI

/// knot.alert：屏幕下方弹一个小提示，1.5 秒后淡出（不抢焦点）
@MainActor
enum ScriptAlert {
    private static var panel: NSPanel?
    private static var hideTask: Task<Void, Never>?

    static func show(_ text: String) {
        panel?.close()
        hideTask?.cancel()
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 18, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.preferredMaxLayoutWidth = 480
        let size = label.fittingSize
        let box = NSRect(x: 0, y: 0, width: size.width + 40, height: size.height + 24)
        let content = NSView(frame: box)
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        content.layer?.cornerRadius = 12
        label.frame = NSRect(x: 20, y: 12, width: size.width, height: size.height)
        content.addSubview(label)
        let p = NSPanel(contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = content
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: f.midX - box.width / 2, y: f.minY + f.height * 0.2))
        }
        p.orderFrontRegardless()
        panel = p
        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.3; p.animator().alphaValue = 0 }
            p.close()
        }
    }
}

/// 盯着脚本文件，改了就回调。编辑器常用「写临时文件再替换」的方式保存，所以按修改时间轮询，最稳
@MainActor
final class ScriptWatcher {
    private let url: URL
    private let onChange: () -> Void
    private var timer: Timer?
    private var last: (Date?, Int?)

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        last = Self.stamp(url)
    }

    private static func stamp(_ url: URL) -> (Date?, Int?) {
        let a = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (a?[.modificationDate] as? Date, (a?[.size] as? NSNumber)?.intValue)
    }

    func start() {
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Self.stamp(self.url)
                guard now.0 != self.last.0 || now.1 != self.last.1 else { return }
                self.last = now
                self.onChange()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

/// 快捷键页里的「脚本」：路径、打开 / 新建、状态
struct ScriptSection: View {
    @ObservedObject var engine: ScriptEngine
    var reload: () -> Void

    private var path: String { ScriptEngine.defaultURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }

    var body: some View {
        Section {
            HStack {
                Text(verbatim: path).font(.system(.body, design: .monospaced))
                Spacer()
                if engine.fileExists {
                    Button("打开脚本") { NSWorkspace.shared.open(ScriptEngine.defaultURL) }
                    Button("重新加载") { reload() }
                } else {
                    Button("新建脚本") { create() }
                }
            }
            if let error = engine.error {
                Text("出错：\(error)").foregroundStyle(.red).font(.callout).textSelection(.enabled)
            } else if engine.fileExists {
                Text("已加载，注册了 \(engine.hotkeyCount) 个快捷键").foregroundStyle(.secondary).font(.callout)
            }
        } header: {
            Text("脚本")
        } footer: {
            Text("用 JavaScript 给任意 App 设快捷键、摆放窗口，类似 Hammerspoon。保存后自动重新加载；写法见脚本开头的说明。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func create() {
        let url = ScriptEngine.defaultURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? ScriptEngine.template.write(to: url, atomically: true, encoding: .utf8)
        }
        reload()
        NSWorkspace.shared.open(url)
    }
}
