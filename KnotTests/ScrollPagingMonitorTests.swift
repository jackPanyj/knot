import Testing
import AppKit
@testable import Knot

/// 小组件卡片的滚轮翻页监听是全 App 的：只能接管鼠标在这张卡片上的滚动，别的窗口（比如设置页）必须照常滚
@MainActor
struct ScrollPagingMonitorTests {
    @Test func onlyHandlesEventsOverTheCard() {
        let cardWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        let card = NSView(frame: NSRect(x: 50, y: 50, width: 200, height: 100))
        cardWindow.contentView?.addSubview(card)

        #expect(ScrollPagingMonitor.isOver(card, window: cardWindow, locationInWindow: NSPoint(x: 100, y: 100)))
        #expect(!ScrollPagingMonitor.isOver(card, window: cardWindow, locationInWindow: NSPoint(x: 300, y: 250)))   // 同一个窗口、卡片外
        #expect(!ScrollPagingMonitor.isOver(card, window: other, locationInWindow: NSPoint(x: 100, y: 100)))        // 别的窗口
        #expect(!ScrollPagingMonitor.isOver(nil, window: cardWindow, locationInWindow: NSPoint(x: 100, y: 100)))    // 卡片已经没了
    }
}
