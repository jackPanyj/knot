import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 快捷键页里的「打开 App」：每条一个 App、一个快捷键、窗口摆放位置
struct AppHotkeysSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var status: SettingsStatus

    static let ratios: [Double] = [0.25, 0.33, 0.4, 0.5, 0.55, 0.6, 0.67, 0.75, 0.8, 0.9, 1]

    var body: some View {
        Section {
            let conflicts = AppHotkeyConflicts.find(settings.appHotkeys, knot: settings.hotkeys)
            ForEach($settings.appHotkeys) { $entry in
                AppHotkeyRow(entry: $entry, conflict: conflicts[entry.id], failed: status.failedAppHotkeys.contains(entry.id)) {
                    settings.appHotkeys.removeAll { $0.id == entry.id }
                }
            }
            HStack {
                Button("添加 App…") { addApp() }
                Spacer()
                if settings.appHotkeys.contains(where: { $0.anchor != .none }) && !Permissions.accessibility {
                    Button("摆放窗口需要辅助功能权限") { Permissions.request(.accessibility) }
                        .foregroundStyle(.red)
                }
            }
        } header: {
            Text("打开 App")
        } footer: {
            Text("按快捷键打开（或切到）这个 App，并把窗口摆到主屏的指定位置；比例按主屏可用区域算。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  !settings.appHotkeys.contains(where: { $0.bundleID == id }) else { continue }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            settings.appHotkeys.append(AppHotkey(bundleID: id, name: name))
        }
    }
}

private struct AppHotkeyRow: View {
    @Binding var entry: AppHotkey
    let conflict: String?
    let failed: Bool
    let remove: () -> Void

    private var icon: NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    private func ratioPicker(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        Picker(title, selection: value) {
            ForEach(AppHotkeysSection.ratios, id: \.self) { Text(verbatim: "\(Int(($0 * 100).rounded()))%").tag($0) }
        }
        .labelsHidden().fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                Text(entry.name)
                Spacer()
                if let conflict {
                    Text("与 \(conflict) 冲突").foregroundStyle(.red).font(.callout)
                } else if failed {
                    Text("被占用").foregroundStyle(.red).font(.callout)
                }
                HotkeyRecorderField(combo: entry.combo) { entry.combo = $0 }
                    .frame(width: 130)
                Button { remove() } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .help("删除")
            }
            HStack(spacing: 6) {
                Text("窗口").foregroundStyle(.secondary)
                Picker("窗口", selection: $entry.anchor) {
                    ForEach(WindowAnchor.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                if entry.anchor != .none {
                    Text("宽").foregroundStyle(.secondary).padding(.leading, 8)
                    ratioPicker("宽", $entry.width)
                    Text("高").foregroundStyle(.secondary).padding(.leading, 8)
                    ratioPicker("高", $entry.height)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 28)
        }
    }
}
