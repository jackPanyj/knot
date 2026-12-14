import AppKit
import SwiftUI

struct ClipboardTab: View {
    @ObservedObject var settings: AppSettings
    var clear: () -> Void
    @State private var confirmClear = false
    @State private var newID = ""

    var body: some View {
        Form {
            Picker("保留时长", selection: $settings.clipboardMaxDays) {
                ForEach([7, 30, 90, 365], id: \.self) { Text("\($0) 天").tag($0) }
            }
            Picker("最多保留", selection: $settings.clipboardMaxItems) {
                ForEach([200, 500, 1000, 5000], id: \.self) { Text("\($0) 条").tag($0) }
            }
            Toggle("暂停记录", isOn: $settings.clipboardPaused)
            Section("不记录这些 App 里复制的内容") {
                ForEach(settings.clipboardExcludedBundleIDs, id: \.self) { id in
                    HStack {
                        Text(appName(id))
                        Spacer()
                        Button { settings.clipboardExcludedBundleIDs.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Menu("从正在运行的 App 添加") {
                        ForEach(runningApps, id: \.0) { id, name in
                            Button(name) { if !settings.clipboardExcludedBundleIDs.contains(id) { settings.clipboardExcludedBundleIDs.append(id) } }
                        }
                    }
                    .fixedSize()
                }
            }
            Section {
                Button("清空剪贴板历史…", role: .destructive) { confirmClear = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(String(localized: "清空全部剪贴板历史？钉住的也会删掉，不能恢复。"), isPresented: $confirmClear) {
            Button("清空", role: .destructive, action: clear)
        }
    }

    private var runningApps: [(String, String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .sorted { $0.1 < $1.1 }
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}
