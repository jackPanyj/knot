import AppKit

/// 检查更新：去 GitHub Releases 看最新版本，比当前新就提示下载 DMG
enum UpdateChecker {
    static let repo = "jackPanyj/knot"
    static let latestURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!

    struct Release: Equatable, Sendable {
        let version: String
        let notes: String
        let pageURL: URL
        let dmgURL: URL?
    }

    enum Decision: Equatable { case available, upToDate, skipped }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// "v0.2.0" 比 "0.1.9" 新？按点分开逐段比数字，缺的段算 0；解析不了的不算新
    static func isNewer(_ remote: String, than local: String) -> Bool {
        func parts(_ s: String) -> [Int]? {
            let t = s.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let p = t.split(separator: ".").map { Int($0) }
            return p.isEmpty || p.contains(nil) ? nil : p.compactMap { $0 }
        }
        guard let r = parts(remote), let l = parts(local) else { return false }
        for i in 0..<max(r.count, l.count) {
            let a = i < r.count ? r[i] : 0, b = i < l.count ? l[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    static func parse(_ data: Data) throws -> Release {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Raw: Decodable { let tag_name: String; let html_url: URL; let body: String?; let assets: [Asset] }
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        let version = raw.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let dmg = raw.assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browser_download_url
        return Release(version: version, notes: raw.body ?? "", pageURL: raw.html_url, dmgURL: dmg)
    }

    static func decide(_ r: Release, current: String, skipped: String?) -> Decision {
        guard isNewer(r.version, than: current) else { return .upToDate }
        return r.version == skipped ? .skipped : .available
    }

    /// 下载到的是不是安装包：出错页面也会「下载成功」，看状态码和大小（安装包有好几 MB）
    static func isGoodDownload(_ r: URLResponse, bytes: Int) -> Bool { (r as? HTTPURLResponse)?.statusCode == 200 && bytes > 500_000 }

    /// 自动检查一天最多一次
    static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) > 86_400
    }

    static func fetchLatest() async throws -> Release {
        var req = URLRequest(url: latestURL, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { throw UpdateError.noRelease }
        guard http.statusCode == 200 else { throw UpdateError.http(http.statusCode) }
        return try parse(data)
    }

    enum UpdateError: LocalizedError {
        case noRelease, http(Int)
        var errorDescription: String? {
            switch self {
            case .noRelease: String(localized: "还没有发布过版本")
            case .http(let c): String(localized: "GitHub 返回 \(c)")
            }
        }
    }
}

/// 定时检查 + 弹窗 + 下载
@MainActor
final class UpdateManager {
    static var shared: UpdateManager?
    private let settings: AppSettings
    private var timer: Timer?
    private var checking = false
    /// 正在下载新版（这时不能自动重启）
    private(set) var downloading = false

    init(settings: AppSettings) { self.settings = settings }

    /// 启动 30 秒后看一次，之后每 6 小时看一下是不是满一天了
    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.autoCheck() }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.autoCheck() } }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func autoCheck() {
        guard settings.autoCheckUpdates, UpdateChecker.isDue(lastCheck: settings.lastUpdateCheck, now: Date()) else { return }
        Task { await check(manual: false) }
    }

    /// manual：用户点了「检查更新…」——已是最新、出错也要告诉他
    func check(manual: Bool) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let r = try await UpdateChecker.fetchLatest()
            settings.lastUpdateCheck = Date()
            switch UpdateChecker.decide(r, current: UpdateChecker.currentVersion, skipped: manual ? nil : settings.skippedUpdateVersion) {
            case .available: await offer(r)
            case .skipped: break
            case .upToDate:
                if manual { await info(String(localized: "已是最新版本"), String(localized: "当前版本 \(UpdateChecker.currentVersion)")) }
            }
        } catch {
            AppLog.shared.write("update check failed: \(error.localizedDescription)", level: "warn")
            if manual { await info(String(localized: "检查更新失败"), error.localizedDescription) }
        }
    }

    private func offer(_ r: Release) async {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = String(localized: "Knot \(r.version) 可以更新了")
        let notes = r.notes.count > 800 ? String(r.notes.prefix(800)) + "…" : r.notes
        a.informativeText = String(localized: "当前版本 \(UpdateChecker.currentVersion)。下载后把 Knot 拖进「应用程序」替换旧版，再从菜单退出 Knot 重新打开。") + (notes.isEmpty ? "" : "\n\n" + notes)
        a.addButton(withTitle: String(localized: "下载"))
        a.addButton(withTitle: String(localized: "以后再说"))
        a.addButton(withTitle: String(localized: "跳过这个版本"))
        switch await ModalAlert.show(a) {
        case .alertFirstButtonReturn: download(r)
        case .alertThirdButtonReturn: settings.skippedUpdateVersion = r.version
        default: break
        }
    }

    typealias Release = UpdateChecker.Release

    /// 下载 DMG 到「下载」并打开（会挂载出拖拽安装的窗口）；没有 DMG 就打开发布页
    private func download(_ r: Release) {
        guard let url = r.dmgURL else { NSWorkspace.shared.open(r.pageURL); return }
        downloading = true
        Task {
            defer { downloading = false }
            do {
                let (tmp, resp) = try await URLSession.shared.download(from: url)
                let bytes = (try? FileManager.default.attributesOfItem(atPath: tmp.path)[.size] as? Int) ?? 0
                guard UpdateChecker.isGoodDownload(resp, bytes: bytes) else { throw URLError(.badServerResponse) }
                let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                var dest = downloads.appendingPathComponent(url.lastPathComponent)
                var n = 2
                while FileManager.default.fileExists(atPath: dest.path) {
                    dest = downloads.appendingPathComponent("\((url.lastPathComponent as NSString).deletingPathExtension) \(n).dmg")
                    n += 1
                }
                try FileManager.default.moveItem(at: tmp, to: dest)
                NSWorkspace.shared.open(dest)
            } catch {
                NSWorkspace.shared.open(url)   // 自己下载失败就交给浏览器
            }
        }
    }

    private func info(_ title: String, _ text: String) async {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        await ModalAlert.show(a)
    }
}
