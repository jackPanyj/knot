import Testing
import CoreGraphics
@testable import Knot

struct OverlayCursorTests {
    let sel = CGRect(x: 100, y: 100, width: 200, height: 100)

    @Test func crosshairWithoutSelection() {
        #expect(OverlayCursor.kind(at: CGPoint(x: 5, y: 5), selection: nil, locked: false, dragging: nil) == .crosshair)
    }

    @Test func handlesGetResizeCursors() {
        #expect(OverlayCursor.kind(at: CGPoint(x: 100, y: 200), selection: sel, locked: false, dragging: nil) == .resize(.topLeft))
        #expect(OverlayCursor.kind(at: CGPoint(x: 300, y: 150), selection: sel, locked: false, dragging: nil) == .resize(.right))
        #expect(OverlayCursor.kind(at: CGPoint(x: 200, y: 100), selection: sel, locked: false, dragging: nil) == .resize(.bottom))
    }

    @Test func insideSelectionMoves() {
        #expect(OverlayCursor.kind(at: CGPoint(x: 200, y: 150), selection: sel, locked: false, dragging: nil) == .move)
        // 有选区后，选区外是普通箭头（和 Xnip、Snipaste 一样，十字只在还没选的时候用）
        #expect(OverlayCursor.kind(at: CGPoint(x: 10, y: 10), selection: sel, locked: false, dragging: nil) == .arrow)
    }

    /// 开始标注后选区锁定：里面是画笔十字，边角也不再能拖
    @Test func lockedSelectionIsCrosshair() {
        #expect(OverlayCursor.kind(at: CGPoint(x: 200, y: 150), selection: sel, locked: true, dragging: nil) == .crosshair)
        #expect(OverlayCursor.kind(at: CGPoint(x: 100, y: 200), selection: sel, locked: true, dragging: nil) == .crosshair)
    }

    /// 拖动中光标保持不变（鼠标甩出手柄范围也不跳回十字）
    @Test func draggingKeepsCursor() {
        #expect(OverlayCursor.kind(at: CGPoint(x: 900, y: 900), selection: sel, locked: false, dragging: .resize(.left)) == .resize(.left))
        #expect(OverlayCursor.kind(at: CGPoint(x: 900, y: 900), selection: sel, locked: false, dragging: .move) == .move)
    }
}
