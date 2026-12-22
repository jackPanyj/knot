import AppKit
import AVKit

/// 剪头尾的窗口：系统播放器自带的剪辑条（和 QuickTime 一样，拖黄色两头），点「剪辑」后覆盖原文件
@MainActor
final class VideoTrimWindow: NSWindow {
    private static var current: VideoTrimWindow?
    private let url: URL
    private let playerView = AVPlayerView()
    private let onDone: (URL) -> Void

    /// onDone：剪好（或没改动直接点了剪辑）后回调，拿到的还是原来那个文件地址
    static func open(_ url: URL, onDone: @escaping (URL) -> Void) {
        current?.close()
        let w = VideoTrimWindow(url: url, onDone: onDone)
        current = w
        // 剪辑要键盘鼠标，这时把 Knot 切到前台
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.startTrimming()
    }

    init(url: URL, onDone: @escaping (URL) -> Void) {
        self.url = url
        self.onDone = onDone
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let size = CGSize(width: min(960, visible.width * 0.7), height: min(620, visible.height * 0.7))
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable],
                   backing: .buffered, defer: false)
        title = String(localized: "剪辑 · \(url.lastPathComponent)")
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        playerView.controlsStyle = .inline
        playerView.player = AVPlayer(url: url)
        contentView = playerView
        center()
    }

    var hasPlayer: Bool { playerView.player != nil }

    /// 点红色按钮关掉：放掉视频，不然声音还在后台放、文件也一直占着
    override func close() {
        playerView.player?.pause()
        playerView.player = nil
        super.close()
        if Self.current === self { Self.current = nil }
    }

    private func startTrimming() {
        Task {
            // 播放器准备好之后才能进剪辑模式
            for _ in 0..<50 where !playerView.canBeginTrimming { try? await Task.sleep(for: .milliseconds(100)) }
            guard playerView.canBeginTrimming, isVisible else { close(); return }
            playerView.beginTrimming { [weak self] result in
                guard let self else { return }
                if result == .okButton { self.applyTrim() } else { self.finish() }
            }
        }
    }

    private func applyTrim() {
        guard let item = playerView.player?.currentItem else { finish(); return }
        let range = VideoTrimmer.range(start: item.reversePlaybackEndTime, end: item.forwardPlaybackEndTime, duration: item.duration)
        playerView.player?.pause()
        guard let range else { finish(done: true); return }
        title = String(localized: "正在剪辑…")
        playerView.player = nil   // 放掉文件再覆盖
        Task {
            do {
                try await VideoTrimmer.trim(url, range: range)
                finish(done: true)
            } catch {
                let alert = NSAlert()
                alert.messageText = String(localized: "剪辑没成功")
                alert.informativeText = error.localizedDescription
                await ModalAlert.show(alert)
                finish()
            }
        }
    }

    private func finish(done: Bool = false) {
        playerView.player?.pause()
        playerView.player = nil
        orderOut(nil)
        if done { onDone(url) }
        if Self.current === self { Self.current = nil }
    }
}
