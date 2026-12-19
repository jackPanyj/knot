import AppKit
import SwiftUI

/// 给设置窗口看的运行状态（快捷键注册结果等）
@MainActor
final class SettingsStatus: ObservableObject {
    @Published var failedHotkeys: Set<HotkeyAction> = []
    @Published var hotkeyConflicts: [HotkeyAction: String] = [:]
    /// 脚本（快捷键页显示状态；测试里没有）
    var script: ScriptEngine?
    var reloadScript: () -> Void = {}
    @Published var page: SettingsPage = .general
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, hotkeys, capture, record, translation, clipboard, widgets, ai, twoFactor, menuBar, script, permissions
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "通用")
        case .hotkeys: String(localized: "快捷键")
        case .capture: String(localized: "截图")
        case .record: String(localized: "录屏")
        case .menuBar: String(localized: "菜单栏")
        case .script: String(localized: "脚本")
        case .widgets: String(localized: "小组件")
        case .ai: "AI"
        case .translation: String(localized: "翻译")
        case .clipboard: String(localized: "剪贴板")
        case .twoFactor: String(localized: "两步验证")
        case .permissions: String(localized: "权限")
        }
    }

    var icon: String {
        switch self {
        case .general: "gearshape"
        case .hotkeys: "keyboard"
        case .capture: "camera.viewfinder"
        case .record: "record.circle"
        case .menuBar: "menubar.rectangle"
        case .script: "chevron.left.forwardslash.chevron.right"
        case .widgets: "square.grid.2x2"
        case .ai: "sparkles"
        case .translation: "character.bubble"
        case .clipboard: "doc.on.clipboard"
        case .twoFactor: "lock.rotation"
        case .permissions: "lock.shield"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .hotkeys: .blue
        case .capture: .cyan
        case .record: .red
        case .menuBar: .brown
        case .script: .pink
        case .widgets: .indigo
        case .ai: .orange
        case .translation: .teal
        case .clipboard: .purple
        case .twoFactor: .mint
        case .permissions: .green
        }
    }
}

/// Raycast 风格：左边侧栏，右边内容
struct SettingsRoot: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var status: SettingsStatus
    let clearClipboard: () -> Void
    var widgetStore: WidgetDataStore?
    var twoFactorStore: TwoFactorStore = .shared

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: $status.page) { p in
                Label {
                    Text(p.title)
                } icon: {
                    Image(systemName: p.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20).background(RoundedRectangle(cornerRadius: 5).fill(p.tint.gradient))
                }
                .tag(p)
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            Group {
                switch status.page {
                case .general: GeneralTab(settings: settings)
                case .hotkeys: HotkeysTab(settings: settings, status: status)
                case .capture: CaptureTab(settings: settings)
                case .record: RecordTab(settings: settings)
                case .menuBar: MenuBarTab(settings: settings)
                case .script: ScriptTab(settings: settings, status: status)
                case .widgets: WidgetsSettingsPage(settings: settings, store: widgetStore)
                case .ai: AISettingsPage(settings: settings)
                case .translation: TranslationTab(settings: settings)
                case .clipboard: ClipboardTab(settings: settings, clear: clearClipboard)
                case .twoFactor: TwoFactorPage(store: twoFactorStore)
                case .permissions: PermissionsTab()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationTitle(status.page.title)
        }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let settings: AppSettings
    private let status: SettingsStatus
    private let clearClipboard: () -> Void
    var widgetStore: WidgetDataStore?
    var twoFactorStore: TwoFactorStore = .shared
    var windowForTesting: NSWindow? { window }

    init(settings: AppSettings, status: SettingsStatus, clearClipboard: @escaping () -> Void) {
        self.settings = settings
        self.status = status
        self.clearClipboard = clearClipboard
    }

    func show(page: SettingsPage? = nil) {
        if let page { status.page = page }
        if window == nil {
            let root = SettingsRoot(settings: settings, status: status, clearClipboard: clearClipboard, widgetStore: widgetStore, twoFactorStore: twoFactorStore)
                .frame(minWidth: 780, minHeight: 520)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = String(localized: "Knot 设置")
            w.titlebarAppearsTransparent = true
            w.toolbarStyle = .unified
            w.isReleasedWhenClosed = false
            // 窗口上次留在别的桌面时也挪到当前桌面打开，不然「打开」就像没反应
            w.collectionBehavior.insert(.moveToActiveSpace)
            w.contentView = NSHostingView(rootView: root)
            w.center()
            // 关掉设置就变回菜单栏 App（Dock 图标消失）
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { _ = NSApp.setActivationPolicy(.accessory) }
            }
            window = w
        }
        if let w = window {
            AppLog.shared.write("settings show: visible=\(w.isVisible) onActiveSpace=\(w.isOnActiveSpace) appActive=\(NSApp.isActive)")
            // 接了外接显示器时，跟着鼠标开在你正在看的那块屏上
            if let f = PanelPlacement.frameOnScreen(of: w.frame, mouse: NSEvent.mouseLocation, screens: NSScreen.screens.map(\.visibleFrame)) {
                w.setFrame(f, display: false)
            }
            // Knot 不是前台 App 时（启动器是不激活的浮窗）激活请求可能被系统拒绝；先强制放到最前
            w.orderFrontRegardless()
        }
        // 菜单栏 App（accessory）的窗口常被系统排到正在用的 App 后面；打开设置期间临时当普通 App（Ice、Raycast 等也这么做）
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // 从启动器打开时，启动器收起来会把焦点还给原来的 App；稍等一下再抢一次
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let w = self?.window, w.isVisible, !(NSApp.isActive && w.isKeyWindow) else { return }
            NSApp.activate(ignoringOtherApps: true)
            w.orderFrontRegardless()
            w.makeKeyAndOrderFront(nil)
        }
    }
}
