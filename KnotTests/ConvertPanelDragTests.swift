import Testing
import AppKit
import SwiftUI
@testable import Knot

/// 格式转换窗口没有标题栏，按住空白处就能拖（含触控板三指拖移：系统的「拖背景移动」对它不起作用）
@MainActor
@Suite(.serialized) struct ConvertPanelDragTests {
    final class Calls { var choose = 0 }

    /// 屏幕外、全透明的窗口，不抢焦点
    private func window(files: [String]) async throws -> (ConvertModel, NSWindow, Calls) {
        let m = ConvertModel()
        m.add(files.map { URL(fileURLWithPath: $0) })
        let calls = Calls()
        let w = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 440, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.alphaValue = 0
        let host = NSHostingView(rootView: ConvertView(model: m, choose: { calls.choose += 1 }, close: {}))
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        w.setContentSize(host.fittingSize)
        w.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300))
        return (m, w, calls)
    }

    /// 从 (x, y)（左上角算）按下，拖 40 点再松手，返回窗口挪了多少
    private func drag(_ w: NSWindow, _ x: CGFloat, _ y: CGFloat) async throws -> CGFloat {
        var mouse = CGPoint(x: 1000, y: 500)
        WindowDragger.mouseLocation = { mouse }
        defer { WindowDragger.mouseLocation = { NSEvent.mouseLocation } }
        let before = w.frame.minX, top = w.frame.height
        for (type, dx) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 10), (.leftMouseDragged, 40), (.leftMouseUp, 40)] {
            mouse.x = 1000 + dx
            let e = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x + dx, y: top - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.postEvent(e, atStart: false)
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(80))
        return w.frame.minX - before
    }

    @Test func dragsFromEmptyAreas() async throws {
        let (_, w, _) = try await window(files: [])
        defer { w.close() }
        #expect(try await drag(w, 90, 24) > 20, "标题")
        #expect(try await drag(w, 60, 90) > 20, "拖文件进来的那块")
    }

    @Test func dragsWithFiles() async throws {
        let (_, w, _) = try await window(files: ["/a/1.mov"])
        defer { w.close() }
        let h = w.frame.height
        #expect(try await drag(w, 220, 24) > 20, "标题右边的空白")
        #expect(try await drag(w, 260, 76) > 20, "文件那一行")
        #expect(try await drag(w, 6, h / 2) > 20, "边上的空隙")
        #expect(try await drag(w, 400, 135) > 20, "选项框里的空白")
        #expect(try await drag(w, 200, h - 26) > 20, "底部的空白")
    }

    /// 拖质量滑块是调质量，窗口不能跟着跑；按钮照常能点
    @Test func controlsStillWork() async throws {
        let (m, w, calls) = try await window(files: ["/a/1.jpg"])
        defer { w.close() }
        m.quality = 0.65   // 滑块（x 70～270，范围 30%～100%）正中间
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await drag(w, 170, 172) == 0)
        #expect(m.quality != 0.65, "没拖到滑块上，这条测试就没意义")
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 354, y: w.frame.height - 25), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.postEvent(e, atStart: false)
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(calls.choose == 1, "右上角的加号")
    }
}
