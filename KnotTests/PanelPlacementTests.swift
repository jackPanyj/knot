import Testing
import CoreGraphics
@testable import Knot

struct PanelPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
    let size = CGSize(width: 400, height: 300)

    @Test func belowRightOfPointWhenRoomy() {
        let o = PanelPlacement.origin(for: size, near: CGPoint(x: 100, y: 800), in: screen)
        #expect(o == CGPoint(x: 112, y: 800 - 12 - 300))
    }

    @Test func flipsAboveWhenNoRoomBelow() {
        let o = PanelPlacement.origin(for: size, near: CGPoint(x: 100, y: 100), in: screen)
        #expect(o == CGPoint(x: 112, y: 112))
    }

    @Test func clampsInsideVisibleFrameOnRightEdge() {
        let o = PanelPlacement.origin(for: size, near: CGPoint(x: 1500, y: 500), in: screen)
        let frame = CGRect(origin: o, size: size)
        #expect(screen.contains(frame))
    }

    @Test func clampsWhenTallerThanBothSides() {
        let tall = CGSize(width: 400, height: 900)
        let o = PanelPlacement.origin(for: tall, near: CGPoint(x: 100, y: 472), in: screen)
        #expect(screen.contains(CGRect(origin: o, size: tall)))
    }
}

/// 设置窗口跟着鼠标所在的屏幕打开（接了外接显示器时，别开在另一块屏上）
struct SettingsScreenPlacementTests {
    let laptop = CGRect(x: 0, y: 0, width: 1512, height: 945)          // 自带屏的可用区域
    let monitor = CGRect(x: 1512, y: -98, width: 1920, height: 1050)  // 外接屏的可用区域

    @Test func movesToMouseScreen() {
        let w = CGRect(x: 346, y: 186, width: 820, height: 572)   // 在自带屏中间
        let f = PanelPlacement.frameOnScreen(of: w, mouse: CGPoint(x: 2190, y: 30), screens: [laptop, monitor])
        #expect(f == CGRect(x: 1512 + (1920 - 820) / 2, y: -98 + (1050 - 572) / 2, width: 820, height: 572))
    }

    @Test func staysWhenAlreadyOnMouseScreen() {
        let w = CGRect(x: 1700, y: 100, width: 820, height: 572)
        #expect(PanelPlacement.frameOnScreen(of: w, mouse: CGPoint(x: 2190, y: 30), screens: [laptop, monitor]) == nil)
    }

    @Test func shrinksToFitSmallScreen() {
        let small = CGRect(x: 0, y: 0, width: 700, height: 500)
        let f = PanelPlacement.frameOnScreen(of: CGRect(x: 2000, y: 0, width: 820, height: 572), mouse: CGPoint(x: 10, y: 10), screens: [small, monitor])
        #expect(f == CGRect(x: 0, y: 0, width: 700, height: 500))
    }

    @Test func mouseOffAllScreensLeavesWindow() {
        let w = CGRect(x: 346, y: 186, width: 820, height: 572)
        #expect(PanelPlacement.frameOnScreen(of: w, mouse: CGPoint(x: -5000, y: 0), screens: [laptop, monitor]) == nil)
    }
}
