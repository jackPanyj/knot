import CoreGraphics
import Foundation

enum Tool: String, CaseIterable, Sendable {
    case rect, ellipse, arrow, line, pen, text, mosaic, highlighter, step
}

struct RGBA: Equatable, Hashable, Sendable {
    var r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(hex: UInt32) {
        self.init(r: CGFloat((hex >> 16) & 0xFF) / 255, g: CGFloat((hex >> 8) & 0xFF) / 255, b: CGFloat(hex & 0xFF) / 255)
    }

    static let red = RGBA(hex: 0xFF3B30)
    static let orange = RGBA(hex: 0xFF9500)
    static let yellow = RGBA(hex: 0xFFCC00)
    static let green = RGBA(hex: 0x34C759)
    static let blue = RGBA(hex: 0x007AFF)
    static let purple = RGBA(hex: 0xAF52DE)
    static let white = RGBA(hex: 0xFFFFFF)
    static let black = RGBA(hex: 0x000000)
    static let palette: [RGBA] = [.red, .orange, .yellow, .green, .blue, .purple, .white, .black]
}

enum Width: CGFloat, CaseIterable, Sendable {
    case thin = 2, medium = 4, thick = 8
    var fontSize: CGFloat { switch self { case .thin: 14; case .medium: 18; case .thick: 26 } }
    var stepRadius: CGFloat { switch self { case .thin: 10; case .medium: 13; case .thick: 17 } }
}

/// 一个标注。points 是选区内的点坐标（左下原点）
struct Shape: Identifiable, Equatable, Sendable {
    var id = UUID()
    var tool: Tool
    var points: [CGPoint]
    var color: RGBA
    var width: Width
    var text: String?
    var stepNumber: Int?

    /// 用来点选的范围
    var bounds: CGRect {
        switch tool {
        case .step:
            let r = width.stepRadius
            return CGRect(x: points[0].x - r, y: points[0].y - r, width: r * 2, height: r * 2)
        case .text:
            let size = AnnotationRenderer.textSize(self)
            return CGRect(x: points[0].x, y: points[0].y - size.height, width: size.width, height: size.height)
        default:
            let xs = points.map(\.x), ys = points.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .null }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    func moved(by d: CGVector) -> Shape {
        var s = self
        s.points = points.map { CGPoint(x: $0.x + d.dx, y: $0.y + d.dy) }
        return s
    }
}

/// 全部标注 + 撤销 / 重做。每次 add / update / remove 是一步
struct AnnotationModel {
    private(set) var shapes: [Shape] = []
    private var undoStack: [[Shape]] = []
    private var redoStack: [[Shape]] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var nextStepNumber: Int { (shapes.compactMap(\.stepNumber).max() ?? 0) + 1 }

    private mutating func record() {
        undoStack.append(shapes)
        redoStack.removeAll()
    }

    mutating func add(_ shape: Shape) {
        record()
        shapes.append(shape)
    }

    mutating func update(_ id: UUID, _ change: (inout Shape) -> Void) {
        guard let i = shapes.firstIndex(where: { $0.id == id }) else { return }
        record()
        change(&shapes[i])
    }

    mutating func remove(_ id: UUID) {
        guard shapes.contains(where: { $0.id == id }) else { return }
        record()
        shapes.removeAll { $0.id == id }
    }

    mutating func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(shapes)
        shapes = prev
    }

    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(shapes)
        shapes = next
    }

    /// 最上面那个命中的标注
    func hitTest(_ p: CGPoint) -> UUID? {
        shapes.last { s in
            let slop = s.width.rawValue + 4
            switch s.tool {
            case .pen, .highlighter, .line, .arrow:
                return Self.distance(p, toPolyline: s.points) <= slop * (s.tool == .highlighter ? 3 : 1)
            default:
                return s.bounds.insetBy(dx: -slop, dy: -slop).contains(p)
            }
        }?.id
    }

    static func distance(_ p: CGPoint, toPolyline pts: [CGPoint]) -> CGFloat {
        guard let first = pts.first else { return .infinity }
        if pts.count == 1 { return hypot(p.x - first.x, p.y - first.y) }
        var best = CGFloat.infinity
        for (a, b) in zip(pts, pts.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y
            let len2 = dx * dx + dy * dy
            let t = len2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
            best = min(best, hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)))
        }
        return best
    }
}
