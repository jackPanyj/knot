import CoreGraphics

/// 某块屏在截图那一刻的画面
struct FrozenScreen: @unchecked Sendable {
    let displayID: CGDirectDisplayID
    /// 全局点坐标，AppKit 左下原点
    let frame: CGRect
    let scale: CGFloat
    let image: CGImage

    var geometry: ScreenGeometry { ScreenGeometry(displayID: displayID, frame: frame, scale: scale) }
}

/// 某块屏的位置和缩放，不带画面（截完以后只留这个，整屏画面不跟着结果走）
struct ScreenGeometry: Sendable, Equatable {
    let displayID: CGDirectDisplayID
    /// 全局点坐标，AppKit 左下原点
    let frame: CGRect
    let scale: CGFloat
}

extension CGImage {
    /// 截图结果是从整屏画面裁出来的，裁出来的图和整屏共用一块内存：复制一份，整屏画面才能放掉
    func detachedCopy() -> CGImage {
        guard let space = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return self }
        ctx.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? self
    }
}

struct WindowTarget: Sendable, Equatable {
    let windowID: CGWindowID
    /// 全局点坐标，AppKit 左下原点
    let frame: CGRect
    let title: String?
}

/// 选区的八个拖拽点（AppKit 坐标：top = maxY）
enum Handle: CaseIterable { case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left }

enum SelectionGeometry {
    static let minSize: CGFloat = 4
    static let handleRadius: CGFloat = 6

    static func normalized(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// 选区（全局点坐标）→ 该屏截图里的像素矩形（图像左上原点），超出屏幕的部分裁掉
    static func cropRect(selection: CGRect, screen: FrozenScreen) -> CGRect {
        let clipped = selection.intersection(screen.frame)
        guard !clipped.isNull else { return .zero }
        let localX = clipped.minX - screen.frame.minX
        let localTop = screen.frame.maxY - clipped.maxY
        let r = CGRect(x: localX * screen.scale, y: localTop * screen.scale,
                       width: clipped.width * screen.scale, height: clipped.height * screen.scale)
        return r.integral.intersection(CGRect(x: 0, y: 0, width: screen.image.width, height: screen.image.height))
    }

    /// windows 按前后层级排列（最前的在前）
    static func topWindow(at p: CGPoint, in windows: [WindowTarget]) -> WindowTarget? {
        windows.first { $0.frame.contains(p) }
    }

    /// 单击选中窗口后要不要单独再截一次：被前面的窗口挡住了、或者要窗口阴影才截；
    /// 否则直接用冻结的屏幕画面——单独截时窗口后面是空的，毛玻璃（翻译窗口、很多系统窗口）会变成一块灰
    static func needsSeparateCapture(_ target: WindowTarget, in windows: [WindowTarget], shadow: Bool) -> Bool {
        if shadow { return true }
        guard let i = windows.firstIndex(of: target) else { return false }
        return windows[..<i].contains { $0.frame.intersects(target.frame) }
    }

    static func resize(_ r: CGRect, handle: Handle, to p: CGPoint) -> CGRect {
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        switch handle {
        case .topLeft, .left, .bottomLeft: minX = min(p.x, maxX - minSize)
        case .topRight, .right, .bottomRight: maxX = max(p.x, minX + minSize)
        default: break
        }
        switch handle {
        case .topLeft, .top, .topRight: maxY = max(p.y, minY + minSize)
        case .bottomLeft, .bottom, .bottomRight: minY = min(p.y, maxY - minSize)
        default: break
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func handlePoints(_ r: CGRect) -> [(Handle, CGPoint)] {
        [(.topLeft, CGPoint(x: r.minX, y: r.maxY)), (.top, CGPoint(x: r.midX, y: r.maxY)),
         (.topRight, CGPoint(x: r.maxX, y: r.maxY)), (.right, CGPoint(x: r.maxX, y: r.midY)),
         (.bottomRight, CGPoint(x: r.maxX, y: r.minY)), (.bottom, CGPoint(x: r.midX, y: r.minY)),
         (.bottomLeft, CGPoint(x: r.minX, y: r.minY)), (.left, CGPoint(x: r.minX, y: r.midY))]
    }

    static func handle(at p: CGPoint, in r: CGRect) -> Handle? {
        handlePoints(r).first { hypot($0.1.x - p.x, $0.1.y - p.y) <= handleRadius + 2 }?.0
    }
}
