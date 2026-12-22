import AppKit
import Combine
import SwiftUI

/// 一张钉到桌面的小组件
struct PinnedWidget: Codable, Equatable, Sendable {
    var id: String
    /// 窗口左下角（全局点坐标）
    var x: Double
    var y: Double
    /// 浮在所有窗口上面；否则放在桌面层（普通窗口下面）
    var onTop: Bool
}

/// 钉住的卡的尺寸、默认位置、图层
enum PinnedWidgetLayout {
    static let cell = CGSize(width: 190, height: 160)
    static let gap: CGFloat = 10

    static func size(for s: WidgetSize, scale: CGFloat) -> CGSize {
        let (cols, rows) = s.span
        let w = cell.width * CGFloat(cols) + gap * CGFloat(cols - 1)
        let h = cell.height * CGFloat(rows) + gap * CGFloat(rows - 1)
        return CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    }

    /// 屏幕右上角，第 n 张往下错开；超出底部就回到顶上再往左挪一列
    static func defaultOrigin(index: Int, size: CGSize, visible vf: CGRect) -> CGPoint {
        let step: CGFloat = 36
        let perColumn = max(1, Int((vf.height - size.height - 40) / step))
        let col = index / perColumn, row = index % perColumn
        let x = vf.maxX - 20 - size.width - CGFloat(col) * (size.width + 20)
        let y = vf.maxY - 20 - size.height - CGFloat(row) * step
        return CGPoint(x: max(vf.minX + 8, x), y: max(vf.minY + 8, y))
    }

    /// 卡在哪块屏上都看不见（外接屏拔掉了、分辨率变小了）：挪到最近那块屏的边上；还看得见就不动
    static func visibleOrigin(_ o: CGPoint, size: CGSize, screens: [CGRect]) -> CGPoint {
        let r = CGRect(origin: o, size: size)
        let seen = screens.contains { let i = $0.intersection(r); return i.width >= 40 && i.height >= 40 }
        guard !seen, let s = screens.min(by: { hypot($0.midX - r.midX, $0.midY - r.midY) < hypot($1.midX - r.midX, $1.midY - r.midY) }) else { return o }
        return CGPoint(x: max(s.minX + 8, min(o.x, s.maxX - size.width - 8)), y: max(s.minY + 8, min(o.y, s.maxY - size.height - 8)))
    }

    /// 桌面层：桌面图标上面、普通窗口下面（像系统桌面小组件）；
    /// 最上层：和菜单栏同级，高过其他 App 的浮动面板（.floating 会被别人的浮窗盖住）
    static func level(onTop: Bool) -> NSWindow.Level {
        onTop ? .statusBar : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }
}

private struct PinnedCardKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// 这张卡钉在桌面上：整张卡用来拖动和单击，卡里的小按钮点不到，不要显示
    var isPinnedCard: Bool {
        get { self[PinnedCardKey.self] }
        set { self[PinnedCardKey.self] = newValue }
    }
}

/// 管理所有钉住的卡：和设置同步，开 / 关窗口
@MainActor
final class PinnedWidgets {
    private let settings: AppSettings
    private let store: WidgetDataStore
    private let open: (LauncherRoute) -> Void
    private let pomodoro: Pomodoro
    private var windows: [String: PinnedWidgetWindow] = [:]
    private var observers = Set<AnyCancellable>()

    init(settings: AppSettings, store: WidgetDataStore, pomodoro: Pomodoro = .shared, open: @escaping (LauncherRoute) -> Void) {
        self.settings = settings
        self.store = store
        self.open = open
        self.pomodoro = pomodoro
        sync()
        // 改了卡的尺寸、启动器大小，或者接上 / 拔掉显示器：重新摆一遍（@Published 是改之前通知，所以隔一轮再读）
        Publishers.Merge3(settings.$widgetSizes.dropFirst().map { _ in }, settings.$launcherSize.dropFirst().map { _ in },
                          NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &observers)
    }

    func frame(of id: String) -> CGRect? { windows[id]?.frame }
    /// 单击一张卡（和真的点一下走同一段代码）
    func tap(_ id: String) { windows[id]?.tapCard() }
    func menu(of id: String) -> NSMenu? { windows[id]?.makeMenu() }

    func isPinned(_ id: String) -> Bool { settings.pinnedWidgets.contains { $0.id == id } }

    func pin(_ id: String) {
        guard !isPinned(id) else { windows[id]?.orderFrontRegardless(); return }
        let size = PinnedWidgetLayout.size(for: settings.widgetSize(id), scale: settings.launcherSize.scale)
        let vf = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let o = PinnedWidgetLayout.defaultOrigin(index: settings.pinnedWidgets.count, size: size, visible: vf)
        settings.pinnedWidgets.append(PinnedWidget(id: id, x: o.x, y: o.y, onTop: true))
        sync()
    }

    func unpin(_ id: String) {
        settings.pinnedWidgets.removeAll { $0.id == id }
        sync()
    }

    /// 按设置开 / 关窗口，并告诉数据层哪些卡要刷新
    func sync() {
        let pins = settings.pinnedWidgets
        for (id, w) in windows where !pins.contains(where: { $0.id == id }) {
            w.close()
            windows[id] = nil
        }
        let scale = settings.launcherSize.scale
        for p in pins {
            let size = PinnedWidgetLayout.size(for: settings.widgetSize(p.id), scale: scale)
            if let w = windows[p.id] {
                w.apply(p, size: size, scale: scale)
            } else {
                let w = PinnedWidgetWindow(pin: p, size: size, scale: scale, store: store, pomodoro: pomodoro, open: open,
                                           moved: { [weak self] id, origin in self?.update(id) { $0.x = origin.x; $0.y = origin.y } },
                                           toggleTop: { [weak self] id in self?.update(id) { $0.onTop.toggle() }; self?.sync() },
                                           unpin: { [weak self] id in self?.unpin(id) })
                windows[p.id] = w
                if !AppDelegate.isRunningTests { w.orderFrontRegardless() }
            }
        }
        store.pinnedIDs = pins.map(\.id)
    }

    private func update(_ id: String, _ change: (inout PinnedWidget) -> Void) {
        guard let i = settings.pinnedWidgets.firstIndex(where: { $0.id == id }) else { return }
        change(&settings.pinnedWidgets[i])
    }
}

/// 一张钉住的卡的窗口：拖动挪位置，单击看详情，右键菜单
@MainActor
final class PinnedWidgetWindow: NSPanel {
    private var pin: PinnedWidget
    private var scale: CGFloat
    private let host: NSHostingView<AnyView>
    private let makeCard: (CGSize, CGFloat) -> AnyView
    private(set) var tapCard: () -> Void = {}
    private(set) var makeMenu: () -> NSMenu = { NSMenu() }

    init(pin: PinnedWidget, size: CGSize, scale: CGFloat, store: WidgetDataStore, pomodoro: Pomodoro, open: @escaping (LauncherRoute) -> Void,
         moved: @escaping (String, CGPoint) -> Void, toggleTop: @escaping (String) -> Void, unpin: @escaping (String) -> Void) {
        self.pin = pin
        self.scale = scale
        let id = pin.id
        makeCard = { size, scale in
            // 字号按全局的放大倍数算，不是观察得到的状态：倍数变了换个 id，整张卡重画
            AnyView(PinnedCardView(store: store, id: id, open: open)
                .environment(\.isPinnedCard, true)
                .environment(\.widgetFit, WidgetFit(width: size.width, height: size.height, scale: scale))
                .id(scale))
        }
        host = NSHostingView(rootView: makeCard(size, scale))
        let origin = PinnedWidgetLayout.visibleOrigin(CGPoint(x: pin.x, y: pin.y), size: size, screens: NSScreen.screens.map(\.visibleFrame))
        super.init(contentRect: CGRect(origin: origin, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = PinnedWidgetLayout.level(onTop: pin.onTop)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        appearance = NSAppearance(named: .darkAqua)
        let container = DragView(host: host)
        tapCard = { [weak store] in
            guard let store else { return }
            // 番茄钟没有详情：点一下开始 / 暂停 / 继续
            if id == BuiltinWidget.pomodoro.id { pomodoro.toggle() }
            else if let route = WidgetCardView.route(for: id, store: store) { open(route) }
            else if let url = store.plugin(id)?.output?.open { NSWorkspace.shared.open(url) }
        }
        container.onClick = { [weak self] in self?.tapCard() }
        container.onMoved = { [weak self] in guard let self else { return }; moved(id, self.frame.origin) }
        makeMenu = { [weak self] in
            guard let self else { return NSMenu() }
            let m = NSMenu()
            let top = NSMenuItem(title: String(localized: "保持在最上层"), action: nil, keyEquivalent: "")
            top.state = self.pin.onTop ? .on : .off
            m.addItem(ClosureMenuItem(top) { toggleTop(id) })
            func add(_ title: String, _ action: @escaping () -> Void) {
                m.addItem(ClosureMenuItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""), handler: action))
            }
            if id == BuiltinWidget.pomodoro.id {
                add(pomodoro.isRunning ? String(localized: "暂停") : pomodoro.state == .idle ? String(localized: "开始") : String(localized: "继续")) { pomodoro.toggle() }
                if pomodoro.state != .idle {
                    add(pomodoro.phase == .focus ? String(localized: "跳过，直接休息") : String(localized: "跳过休息")) { pomodoro.skip() }
                    add(String(localized: "停止")) { pomodoro.stop() }
                }
            } else {
                add(String(localized: "打开详情")) { [weak self] in self?.tapCard() }
            }
            m.addItem(.separator())
            m.addItem(ClosureMenuItem(NSMenuItem(title: String(localized: "取消钉住"), action: nil, keyEquivalent: "")) { unpin(id) })
            return m
        }
        container.makeMenu = { [weak self] in self?.makeMenu() ?? NSMenu() }
        contentView = container
    }

    func apply(_ p: PinnedWidget, size: CGSize, scale: CGFloat) {
        pin = p
        level = PinnedWidgetLayout.level(onTop: p.onTop)
        if frame.size != size || scale != self.scale {
            self.scale = scale
            host.rootView = makeCard(size, scale)
            setContentSize(size)
        }
        let o = PinnedWidgetLayout.visibleOrigin(CGPoint(x: p.x, y: p.y), size: size, screens: NSScreen.screens.map(\.visibleFrame))
        if o != frame.origin { setFrameOrigin(o) }
    }

    /// 接住所有鼠标事件：拖动 = 挪窗口，单击 = 看详情，右键 = 菜单
    private final class DragView: NSView {
        var onClick: () -> Void = {}
        var onMoved: () -> Void = {}
        var makeMenu: () -> NSMenu = { NSMenu() }
        private var start: NSPoint?
        private var dragged = false

        init(host: NSView) {
            super.init(frame: .zero)
            host.translatesAutoresizingMaskIntoConstraints = false
            addSubview(host)
            NSLayoutConstraint.activate([host.leadingAnchor.constraint(equalTo: leadingAnchor), host.trailingAnchor.constraint(equalTo: trailingAnchor),
                                         host.topAnchor.constraint(equalTo: topAnchor), host.bottomAnchor.constraint(equalTo: bottomAnchor)])
        }
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with e: NSEvent) { start = NSEvent.mouseLocation; dragged = false }
        override func mouseDragged(with e: NSEvent) {
            guard let s = start, let w = window else { return }
            let p = NSEvent.mouseLocation
            if !dragged, hypot(p.x - s.x, p.y - s.y) < 3 { return }
            dragged = true
            w.setFrameOrigin(NSPoint(x: w.frame.origin.x + p.x - s.x, y: w.frame.origin.y + p.y - s.y))
            start = p
        }
        override func mouseUp(with e: NSEvent) {
            if dragged { onMoved() } else { onClick() }
            start = nil
        }
        override func rightMouseDown(with e: NSEvent) {
            NSMenu.popUpContextMenu(makeMenu(), with: e, for: self)
        }
    }
}

/// 带闭包的菜单项
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ base: NSMenuItem, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: base.title, action: #selector(fire), keyEquivalent: base.keyEquivalent)
        state = base.state
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}

/// 钉住的卡：和首页同一张卡，外面加圆角毛玻璃底
private struct PinnedCardView: View {
    @ObservedObject var store: WidgetDataStore
    let id: String
    let open: (LauncherRoute) -> Void

    var body: some View {
        WidgetCardView(store: store, id: id, open: open, tappable: false)
            .padding(2)
            .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 16)))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private struct VisualEffect: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let v = NSVisualEffectView()
            v.material = .hudWindow
            v.blendingMode = .behindWindow
            v.state = .active
            return v
        }
        func updateNSView(_ v: NSVisualEffectView, context: Context) {}
    }
}
