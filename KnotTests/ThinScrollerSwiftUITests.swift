import Testing
import SwiftUI
@testable import Knot

@MainActor
struct ThinScrollerSwiftUITests {
    /// 真的 SwiftUI ScrollView（会自己管滚动条样式）里也要变成细滚动条
    @Test func swiftUIScrollViewGetsOverlay() async throws {
        let view = ScrollView { VStack { ForEach(0..<50) { Text("row \($0)") } }.thinScroller() }.frame(width: 200, height: 200)
        let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 200, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: view)
        w.orderFrontRegardless()
        for _ in 0..<5 { try await Task.sleep(for: .milliseconds(50)) }
        func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        let svs = all(w.contentView!)
        #expect(!svs.isEmpty)
        // 滚动条始终隐藏
        #expect(svs.allSatisfy { !$0.hasVerticalScroller || $0.verticalScroller?.isHidden == true || $0.verticalScroller?.alphaValue == 0 })
        w.close()
    }
}
