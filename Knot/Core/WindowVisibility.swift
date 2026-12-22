import AppKit
import SwiftUI

/// 告诉视图「所在的窗口现在看不看得见」。设置窗口关掉只是藏起来，每秒刷新的内容要停下，不然一直在后台重画
struct WindowVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.changed = { if visible != $0 { visible = $0 } } }

    final class Probe: NSView {
        var changed: (Bool) -> Void = { _ in }
        private var token: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            DispatchQueue.main.async { [weak self] in self?.report() }
        }

        private func report() { if let window { changed(window.occlusionState.contains(.visible)) } }
    }
}
