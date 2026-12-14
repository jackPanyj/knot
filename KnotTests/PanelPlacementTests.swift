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
