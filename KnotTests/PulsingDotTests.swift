import Testing
import AppKit
import SwiftUI
@testable import Knot

/// 藏起来的窗口不能还在后台重画（以前关掉双语字幕后，红点动画一直占着 20% 左右的 CPU）
@MainActor
struct PulsingDotTests {
    private func dots(in v: NSView?) -> [PulsingDotView] {
        guard let v else { return [] }
        return ((v as? PulsingDotView).map { [$0] } ?? []) + v.subviews.flatMap { dots(in: $0) }
    }

    private func settle(_ p: NSWindow) async throws {
        p.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        p.contentView?.layoutSubtreeIfNeeded()
    }

    @Test func captionsContentRemovedWhenClosed() async throws {
        let m = CaptionsModel()
        m.isShown = true
        let p = CaptionsPanel(model: m, close: {}, switchDirection: {})
        try await settle(p)
        #expect(dots(in: p.contentView).count == 1)
        m.isShown = false
        try await settle(p)
        #expect(dots(in: p.contentView).isEmpty)
        m.isShown = true   // 再打开，内容和动画都回来
        try await settle(p)
        #expect(dots(in: p.contentView).first?.isPulsing == true)
        m.isShown = false
        try await settle(p)
    }

    @Test func stopsPulsingWhenPaused() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 20, height: 20), styleMask: .borderless, backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        let v = PulsingDotView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        w.contentView?.addSubview(v)
        v.update(color: .systemRed, pulsing: true, duration: 0.8)
        #expect(v.isPulsing)
        v.update(color: .systemOrange, pulsing: false, duration: 0.8)
        #expect(!v.isPulsing)
    }
}
