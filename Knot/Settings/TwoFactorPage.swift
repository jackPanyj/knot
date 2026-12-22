import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 设置 → 两步验证：账号列表（实时验证码，点一下复制）+ 添加账号
struct TwoFactorPage: View {
    @ObservedObject var store: TwoFactorStore
    @State private var message: String?
    @State private var copiedID: String?
    @State private var renaming: OTPAccount?
    @State private var deleting: OTPAccount?
    @State private var manual = false
    @State private var showGuide = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let message {
                    Label(message, systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                if store.unreadableCount > 0 {
                    HStack {
                        Label("有 \(store.unreadableCount) 个账号暂时读不出来：钥匙串没有放行。账号没有丢。", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Button("再试一次") { store.retryUnreadable() }
                    }
                    .font(.callout)
                }
                if store.accounts.isEmpty { empty } else { list }
                guide
                Label("密钥只保存在这台 Mac 的钥匙串里，不会上传。", systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
        .sheet(item: $renaming) { a in
            AccountSheet(title: String(localized: "重命名"), issuer: a.issuer, name: a.name, askSecret: false) { issuer, name, _ in
                store.rename(a, issuer: issuer, name: name); return nil
            }
        }
        .sheet(isPresented: $manual) {
            AccountSheet(title: String(localized: "手动输入密钥"), issuer: "", name: "", askSecret: true) { issuer, name, secret in
                guard var a = OTPImport.parse(secret).first else { return String(localized: "密钥格式不对：应该是一串字母和 2~7 的数字，或者 otpauth:// 链接") }
                if !issuer.isEmpty || a.issuer.isEmpty { a.issuer = issuer.isEmpty ? String(localized: "未命名") : issuer }
                if !name.isEmpty { a.name = name }
                report([a], source: "")
                return nil
            }
        }
        .confirmationDialog("删除「\(deleting?.title ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("删除", role: .destructive) { if let d = deleting { store.remove(d) }; deleting = nil }
        } message: {
            Text("删除后就不能在 Knot 里生成这个账号的验证码了；手机上的验证器不受影响。")
        }
    }

    /// 设置窗口关掉（藏起来）后不再每秒算一遍验证码
    @State private var windowVisible = true

    // MARK: 顶部

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.accounts.isEmpty ? String(localized: "两步验证") : String(localized: "\(store.accounts.count) 个账号"))
                    .font(.title3.weight(.semibold))
                (Text("启动器里输入 ") + Text("2fa").font(.callout.monospaced()).foregroundColor(.primary)
                 + Text(" 列出全部账号，后面加空格再输入名字筛选（比如 ")
                 + Text("2fa github").font(.callout.monospaced()).foregroundColor(.primary)
                 + Text("），回车复制验证码。"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            addMenu
        }
    }

    private var addMenu: some View {
        Menu {
            Button { scanCamera() } label: { Label("用摄像头扫码", systemImage: "camera.viewfinder") }
            Button { scanScreen() } label: { Label("扫描屏幕上的二维码", systemImage: "qrcode.viewfinder") }
            Button { importImage() } label: { Label("从图片导入…", systemImage: "photo") }
            Button { importClipboard() } label: { Label("从剪贴板导入", systemImage: "doc.on.clipboard") }
            Divider()
            Button { manual = true } label: { Label("手动输入密钥…", systemImage: "keyboard") }
        } label: {
            Label("添加账号", systemImage: "plus")
        }
        .menuStyle(.button).buttonStyle(.borderedProminent).fixedSize()
    }

    // MARK: 列表

    private var list: some View {
        TimelineView(.periodic(from: .now, by: windowVisible ? 1 : 3600)) { ctx in
            VStack(spacing: 0) {
                ForEach(Array(store.accounts.enumerated()), id: \.element.id) { i, a in
                    if i > 0 { Divider().padding(.leading, 56) }
                    row(a, at: ctx.date)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
        }
        .background(WindowVisibility(visible: $windowVisible))
    }

    private func row(_ a: OTPAccount, at date: Date) -> some View {
        let left = TOTP.remaining(at: date, period: a.period)
        let code = a.code(at: date)
        return HStack(spacing: 12) {
            OTPAvatar(account: a, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.body.weight(.medium)).lineLimit(1)
                if !a.subtitle.isEmpty { Text(a.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 12)
            if copiedID == a.id {
                Label("已复制", systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(.green)
            } else {
                OTPCodeText(code: code, remaining: left, size: 20)
            }
            OTPCountdown(remaining: left, period: a.period, size: 18)
            Menu {
                Button("复制验证码") { copy(a, code) }
                Button("重命名…") { renaming = a }
                Divider()
                Button("删除…", role: .destructive) { deleting = a }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { copy(a, code) }
        .help(String(localized: "点一下复制验证码"))
    }

    private func copy(_ a: OTPAccount, _ code: String) {
        NSPasteboard.general.copySecret(code)
        withAnimation { copiedID = a.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copiedID == a.id { withAnimation { copiedID = nil } } }
    }

    // MARK: 空状态 / 说明

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.rotation").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            Text("还没有账号").font(.headline)
            Text("点右上角「添加账号」：可以用摄像头扫手机上谷歌验证器的导出二维码，一次搬好几个。")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private var guide: some View {
        DisclosureGroup(isExpanded: $showGuide) {
            VStack(alignment: .leading, spacing: 6) {
                Text("1. 手机上打开谷歌验证器 → 右上角菜单 → 转移账号 → 导出账号")
                Text("2. 选好要搬的账号，点「下一步」显示二维码")
                Text("3. 这里点「添加账号 → 用摄像头扫码」，把手机屏幕对准 Mac 的摄像头")
                Text("4. 账号多时会分成几张二维码，依次扫完点「完成」")
                Text("手机问要不要删除已导出的账号时选「不删」，留一份当备份。").foregroundStyle(.tertiary)
            }
            .font(.callout).foregroundStyle(.secondary).padding(.top, 6)
        } label: {
            Text("怎么从谷歌验证器搬过来").font(.callout)
        }
    }

    // MARK: 导入

    private func report(_ found: [OTPAccount], source: String) {
        let text: String
        if found.isEmpty {
            text = String(localized: "\(source)里没有找到两步验证的二维码或密钥")
        } else {
            let n = store.add(found)
            text = store.lastAddFailed ? String(localized: "没能写进钥匙串，请再试一次") : n == 0 ? String(localized: "这些账号已经添加过了") : String(localized: "已添加 \(n) 个账号")
        }
        withAnimation { message = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if message == text { withAnimation { message = nil } } }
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

    /// 剪贴板里是 otpauth 链接 / 密钥，或者一张带二维码的图
    private func importClipboard() {
        let pb = NSPasteboard.general
        var found: [OTPAccount] = []
        if let s = pb.string(forType: .string) { found = OTPImport.parse(s) }
        if found.isEmpty, let img = NSImage(pasteboard: pb)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            found = QRReader.accounts(in: img)
        }
        if found.count == 1, found[0].issuer.isEmpty, found[0].name.isEmpty { found[0].issuer = String(localized: "未命名") }
        report(found, source: String(localized: "剪贴板"))
    }
}

/// 重命名 / 手动输入密钥共用的小表单。save 返回错误文字就不关
private struct AccountSheet: View {
    let title: String
    @State var issuer: String
    @State var name: String
    let askSecret: Bool
    let save: (String, String, String) -> String?
    @State private var secret = ""
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Form {
                TextField("发行方", text: $issuer, prompt: Text("比如 GitHub"))
                TextField("账号", text: $name, prompt: Text("比如邮箱，可以不填"))
                if askSecret { TextField("密钥", text: $secret, prompt: Text("网站给的一串字母数字，或 otpauth:// 链接")) }
            }
            .formStyle(.columns)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if let e = save(issuer, name, secret) { error = e } else { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(askSecret && secret.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20).frame(width: 400)
    }
}
