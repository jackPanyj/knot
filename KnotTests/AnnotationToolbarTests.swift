import Testing
import AppKit
import SwiftUI
@testable import Knot

@MainActor
struct AnnotationToolbarTests {
    /// 截图遮罩不一定是 key window：工具条第一下点击就要生效，不能只用来激活窗口
    @Test func toolbarHostAcceptsFirstMouse() {
        let host = ToolbarHostingView(rootView: Text("✓"))
        #expect(host.acceptsFirstMouse(for: nil))
    }
}
