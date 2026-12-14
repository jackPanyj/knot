import AppKit

/// 截图遮罩上的光标：还没选 → 十字；选好后边角 → 缩放箭头，选区里 → 移动，选区外 → 普通箭头
enum OverlayCursor: Equatable {
    case crosshair, arrow, move, resize(Handle)

    static func kind(at p: CGPoint, selection: CGRect?, locked: Bool, dragging: OverlayCursor?) -> OverlayCursor {
        if let dragging { return dragging }
        guard let selection else { return .crosshair }
        // 开始标注后选区锁定：里面画画用十字，外面点了没用，显示普通箭头
        if locked { return selection.insetBy(dx: -1, dy: -1).contains(p) ? .crosshair : .arrow }
        if let h = SelectionGeometry.handle(at: p, in: selection) { return .resize(h) }
        // 选区外是普通箭头（按住拖照样能重新框选）
        return selection.contains(p) ? .move : .arrow
    }

    @MainActor var nsCursor: NSCursor {
        switch self {
        case .crosshair: return .crosshair
        case .arrow: return .arrow
        case .move: return .openHand
        case .resize(let h):
            guard #available(macOS 15, *) else {
                // macOS 14 没有斜向缩放光标：左右、上下用系统的，四个角用十字
                switch h {
                case .left, .right: return .resizeLeftRight
                case .top, .bottom: return .resizeUpDown
                default: return .crosshair
                }
            }
            let pos: NSCursor.FrameResizePosition = switch h {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return .frameResize(position: pos, directions: .all)
        }
    }

    /// macOS 默认只让前台 App 改光标；Knot 截图时不切前台，要打开这个（截图工具通用的做法，私有接口，失败就退回默认行为）
    @MainActor static func allowBackgroundCursor() {
        typealias MainConn = @convention(c) () -> Int32
        typealias SetProp = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_NOW),
              let c = dlsym(h, "_CGSDefaultConnection"), let s = dlsym(h, "CGSSetConnectionProperty") else { return }
        let conn = unsafeBitCast(c, to: MainConn.self)()
        _ = unsafeBitCast(s, to: SetProp.self)(conn, conn, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
