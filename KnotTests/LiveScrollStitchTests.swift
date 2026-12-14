import Testing
import AppKit
import ScreenCaptureKit
@testable import Knot

/// 真屏幕实测（会在屏幕上开一个窗口）：只在 TEST_RUNNER_KNOT_LIVE=1 时跑
@MainActor
struct LiveScrollStitchTests {
    final class Lines: NSView {
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            NSColor.white.setFill(); r.fill()
            let first = max(0, Int(r.minY / 22)), last = Int(r.maxY / 22) + 1
            for i in first...last {
                let s = "第 \(i) 行  The quick brown fox jumps over the lazy dog \(i * 7919 % 1000)" as NSString
                s.draw(at: NSPoint(x: 14, y: CGFloat(i) * 22 + 3), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black])
                if i % 9 == 0 { NSColor.systemBlue.withAlphaComponent(0.15).setFill(); NSRect(x: 0, y: CGFloat(i) * 22, width: r.width, height: 22).fill() }
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["KNOT_LIVE"] == "1"))
    func liveStitch() async throws {
        let screen = NSScreen.main!
        let frame = CGRect(x: screen.visibleFrame.minX + 80, y: screen.visibleFrame.maxY - 620, width: 520, height: 520)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.level = .floating
        let root = NSView(frame: CGRect(origin: .zero, size: frame.size))
        let header = NSTextField(labelWithString: "  固定顶栏 Header")
        header.frame = CGRect(x: 0, y: frame.height - 44, width: frame.width, height: 44)
        header.wantsLayer = true; header.layer?.backgroundColor = NSColor.systemOrange.cgColor
        let sv = NSScrollView(frame: CGRect(x: 0, y: 0, width: frame.width, height: frame.height - 44))
        sv.hasVerticalScroller = true
        sv.scrollerStyle = .overlay
        let doc = Lines(frame: CGRect(x: 0, y: 0, width: frame.width, height: 22 * 400))
        sv.documentView = doc
        root.addSubview(sv); root.addSubview(header)
        win.contentView = root
        win.orderFrontRegardless()
        defer { win.close() }
        try await Task.sleep(for: .milliseconds(400))

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = content.displays.first { $0.displayID == screen.displayID }!
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let c = SCStreamConfiguration()
        c.sourceRect = ScrollCapture.sourceRect(selection: frame, displayFrame: screen.frame)
        c.width = Int(frame.width * screen.backingScaleFactor); c.height = Int(frame.height * screen.backingScaleFactor)
        c.showsCursor = false
        func grab() async throws -> CGImage { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c) }

        let f0 = try await grab()
        var s = ScrollStitcher(first: f0)
        var steps: [ScrollStitcher.Step] = []
        var y: CGFloat = 0
        for i in 0..<10 {
            y += [137, 211, 90.5, 260, 175.5][i % 5]   // 不规则步长，含半点
            sv.contentView.scroll(to: NSPoint(x: 0, y: y))
            sv.reflectScrolledClipView(sv.contentView)
            sv.flashScrollers()   // 让浮动滚动条出现（真实滚动时会出现）
            try await Task.sleep(for: .milliseconds(120))
            steps.append(s.add(try await grab()))
        }
        let out = s.makeImage()!
        try CaptureExporter.png(out, scale: screen.backingScaleFactor).write(to: URL(fileURLWithPath: "/private/tmp/claude-501/s/355790875835/scratchpad/live-stitch.png"))
        print("LIVE steps \(steps) height \(out.height)")
        #expect(!steps.contains(.lost))
        #expect(out.height == Int((y + frame.height) * screen.backingScaleFactor))
    }
}
