import SwiftUI

struct PermissionsTab: View {
    @State private var screen = Permissions.screenRecording
    @State private var accessibility = Permissions.accessibility
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            row(String(localized: "屏幕录制"), String(localized: "截图、截图翻译"), granted: screen, kind: .screenRecording)
            row(Permissions.accessibilityName(), String(localized: "划词翻译取选中文字、剪贴板历史回车直接粘贴（没有时只复制，需要自己 ⌘V）"), granted: accessibility, kind: .accessibility)
            Section {
                Text("授权后如果还不生效，退出 Knot 再打开一次。").font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in
            screen = Permissions.screenRecording
            accessibility = Permissions.accessibility
        }
    }

    private func row(_ title: String, _ usage: String, granted: Bool, kind: PermissionKind) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading) {
                Text(title)
                Text(usage).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("去授权") { Permissions.request(kind) } }
        }
    }
}
