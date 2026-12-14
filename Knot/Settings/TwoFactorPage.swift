import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 设置 → 两步验证：账号列表（实时验证码）+ 各种导入方式
struct TwoFactorPage: View {
    @ObservedObject var store: TwoFactorStore
    @State private var input = ""
    @State private var message: String?
    @State private var renaming: OTPAccount?
    @State private var deleting: OTPAccount?

    var body: some View {
        Form {
            Section {
                if store.accounts.isEmpty {
                    Text("还没有账号。用下面的方式添加，之后在启动器里输入账号名或「2fa」就能复制验证码。")
                        .foregroundStyle(.secondary)
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        ForEach(store.accounts) { a in row(a, at: ctx.date) }
                    }
                }
            }
            Section("添加账号") {
                HStack {
                    Button { scanCamera() } label: { Label("用摄像头扫码", systemImage: "camera.viewfinder") }
                    Button { scanScreen() } label: { Label("扫描屏幕上的二维码", systemImage: "qrcode.viewfinder") }
                    Button { importImage() } label: { Label("从图片导入…", systemImage: "photo") }
                }
                HStack {
                    TextField("粘贴 otpauth:// 链接或密钥", text: $input).onSubmit(addText)
                    Button("添加", action: addText).disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            }
            Section {
                Text("从谷歌验证器搬过来：在手机上打开谷歌验证器 → 右上角菜单 → 转移账号 → 导出账号，选好账号后会显示二维码，用「用摄像头扫码」对准它即可（账号多时会分成几张，依次扫）。")
                Text("密钥只保存在这台 Mac 的钥匙串里，不会上传。")
            }
            .font(.callout).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .sheet(item: $renaming) { a in RenameSheet(account: a) { issuer, name in store.rename(a, issuer: issuer, name: name) } }
        .confirmationDialog("删除「\(deleting?.title ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("删除", role: .destructive) { if let d = deleting { store.remove(d) }; deleting = nil }
        } message: {
            Text("删除后就不能在 Knot 里生成这个账号的验证码了；手机上的验证器不受影响。")
        }
    }

    private func row(_ a: OTPAccount, at date: Date) -> some View {
        let left = TOTP.remaining(at: date, period: a.period)
        let code = a.code(at: date)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title)
                if !a.subtitle.isEmpty { Text(a.subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(TOTP.grouped(code)).font(.system(size: 17, weight: .semibold, design: .monospaced))
                .foregroundStyle(left <= 5 ? Color.red : Color.primary)
            OTPCountdown(remaining: left, period: a.period)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
                message = String(localized: "已复制「\(a.title)」的验证码")
            } label: { Image(systemName: "doc.on.doc") }
            .buttonStyle(.borderless).help(String(localized: "复制验证码"))
            Menu {
                Button("重命名…") { renaming = a }
                Button("删除…", role: .destructive) { deleting = a }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize()
        }
    }

    private func report(_ found: [OTPAccount], source: String) {
        guard !found.isEmpty else { message = String(localized: "\(source)里没有找到两步验证的二维码或密钥"); return }
        let n = store.add(found)
        message = n == 0 ? String(localized: "这些账号已经添加过了") : String(localized: "已添加 \(n) 个账号")
    }

    private func addText() {
        var found = OTPImport.parse(input)
        // 只给了密钥：用不了发行方，先叫「未命名」，之后可以重命名
        if found.count == 1, found[0].issuer.isEmpty, found[0].name.isEmpty { found[0].issuer = String(localized: "未命名") }
        report(found, source: String(localized: "输入的内容"))
        if !found.isEmpty { input = "" }
    }

    private func scanCamera() {
        Task { await CameraQRScanner.show { [store] in store.add($0) } }
    }

    /// 用系统截图框选屏幕上的二维码（比如网站开启两步验证时显示的那个）
    private func scanScreen() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("knot-qr-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", file.path]
        p.terminationHandler = { _ in
            Task { @MainActor in
                defer { try? FileManager.default.removeItem(at: file) }
                guard let img = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                report(QRReader.accounts(in: img), source: String(localized: "截图"))
            }
        }
        try? p.run()
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let found = panel.urls.flatMap { url -> [OTPAccount] in
            guard let img = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
            return QRReader.accounts(in: img)
        }
        report(found, source: String(localized: "图片"))
    }
}

private struct RenameSheet: View {
    let account: OTPAccount
    let save: (String, String) -> Void
    @State private var issuer = ""
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("重命名").font(.headline)
            TextField("发行方（比如 GitHub）", text: $issuer)
            TextField("账号", text: $name)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { save(issuer, name); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 320)
        .onAppear { issuer = account.issuer; name = account.name }
    }
}
