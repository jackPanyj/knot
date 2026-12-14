import Testing
import CoreGraphics
@testable import Knot

/// 截图工具条的悬停提示：默认放在工具条下方、对准按钮；下面放不下就放上面；左右不出屏
struct ToolbarTipTests {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let tip = CGSize(width: 80, height: 22)

    @Test func belowCenteredOnButton() {
        let bar = CGRect(x: 300, y: 400, width: 400, height: 36)
        let o = AnnotationController.tipOrigin(bar: bar, buttonMidX: 100, tipSize: tip, bounds: bounds)
        #expect(o == CGPoint(x: 300 + 100 - 40, y: 400 - 22 - 6))
    }

    @Test func flipsAboveWhenNoRoomBelow() {
        let bar = CGRect(x: 300, y: 10, width: 400, height: 36)
        let o = AnnotationController.tipOrigin(bar: bar, buttonMidX: 100, tipSize: tip, bounds: bounds)
        #expect(o.y == CGFloat(52))
    }

    @Test func clampedInsideScreen() {
        let bar = CGRect(x: 0, y: 400, width: 400, height: 36)
        #expect(AnnotationController.tipOrigin(bar: bar, buttonMidX: 5, tipSize: tip, bounds: bounds).x == 4)
        let right = CGRect(x: 620, y: 400, width: 380, height: 36)
        #expect(AnnotationController.tipOrigin(bar: right, buttonMidX: 375, tipSize: tip, bounds: bounds).x == CGFloat(916))
    }
}
