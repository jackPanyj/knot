import Testing
import CoreGraphics
@testable import Knot

struct AnnotationModelTests {
    private func rect(_ x: CGFloat) -> Shape {
        Shape(tool: .rect, points: [CGPoint(x: x, y: x), CGPoint(x: x + 50, y: x + 50)], color: .red, width: .medium)
    }

    @Test func undoRedoRoundTrip() {
        var m = AnnotationModel()
        m.add(rect(0)); m.add(rect(10))
        m.undo()
        #expect(m.shapes.count == 1)
        #expect(m.canRedo)
        m.redo()
        #expect(m.shapes.count == 2)
        #expect(!m.canRedo)
    }

    @Test func newActionClearsRedo() {
        var m = AnnotationModel()
        m.add(rect(0)); m.add(rect(10))
        m.undo()
        m.add(rect(20))
        #expect(!m.canRedo)
        #expect(m.shapes.count == 2)
    }

    @Test func stepNumbersIncrementAndSurviveUndo() {
        var m = AnnotationModel()
        #expect(m.nextStepNumber == 1)
        m.add(Shape(tool: .step, points: [.zero], color: .red, width: .medium, stepNumber: m.nextStepNumber))
        m.add(Shape(tool: .step, points: [CGPoint(x: 40, y: 0)], color: .red, width: .medium, stepNumber: m.nextStepNumber))
        #expect(m.shapes.map(\.stepNumber) == [1, 2])
        m.undo()
        #expect(m.nextStepNumber == 2)
    }

    @Test func moveIsSingleUndoStep() {
        var m = AnnotationModel()
        let s = rect(0)
        m.add(s)
        m.update(s.id) { $0.points = $0.points.map { CGPoint(x: $0.x + 30, y: $0.y + 30) } }
        #expect(m.shapes[0].points[0] == CGPoint(x: 30, y: 30))
        m.undo()
        #expect(m.shapes[0].points[0] == .zero)
        #expect(m.shapes.count == 1)
    }

    @Test func removeAndUndo() {
        var m = AnnotationModel()
        let s = rect(0)
        m.add(s)
        m.remove(s.id)
        #expect(m.shapes.isEmpty)
        m.undo()
        #expect(m.shapes.count == 1)
    }

    @Test func hitTestPrefersTopmost() {
        var m = AnnotationModel()
        let bottom = rect(0), top = rect(20)
        m.add(bottom); m.add(top)
        #expect(m.hitTest(CGPoint(x: 30, y: 30)) == top.id)
        #expect(m.hitTest(CGPoint(x: 5, y: 5)) == bottom.id)
        #expect(m.hitTest(CGPoint(x: 300, y: 300)) == nil)
    }
}
