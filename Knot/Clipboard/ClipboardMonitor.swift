import AppKit

/// 每 0.5 秒看一次剪贴板有没有变化，有就按规则记进历史
@MainActor
final class ClipboardMonitor {
    private let store: ClipboardStore
    private let settings: AppSettings
    private var timer: Timer?
    private var lastChange = NSPasteboard.general.changeCount
    var onAdded: ((ClipboardItem) -> Void)?
    /// 划词翻译模拟 ⌘C 期间 > 0：这段时间的剪贴板变化一律不记录
    static var suspendCount = 0

    init(store: ClipboardStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    func start() {
        stop()
        lastChange = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        guard Self.suspendCount == 0, !settings.clipboardPaused else { return }
        let snap = Self.snapshot(pb, convertTIFF: false)
        guard let tiff = snap.tiff else { record(snap); return }
        // 大图从 TIFF 转 PNG 要零点几秒，放到后台转，不卡界面
        Task {
            var s = snap
            s.png = await Task.detached { Self.png(fromTIFF: tiff) }.value
            s.tiff = nil
            record(s)
        }
    }

    private func record(_ snap: PasteboardSnapshot) {
        guard ClipboardFilter.shouldRecord(snap, excluded: settings.clipboardExcludedBundleIDs) else { return }
        do {
            if let item = try store.add(snap) { onAdded?(item) }
            try store.prune(maxItems: settings.clipboardMaxItems, maxAge: TimeInterval(settings.clipboardMaxDays) * 86_400)
        } catch {
            knotLog("clipboard store error: \(error)", level: "error")
        }
    }

    nonisolated private static func png(fromTIFF d: Data) -> Data? { NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) }

    /// convertTIFF 为 false 时只有 TIFF 的图原样放在 tiff 里，由调用方去转
    static func snapshot(_ pb: NSPasteboard, convertTIFF: Bool = true) -> PasteboardSnapshot {
        let types = pb.types?.map(\.rawValue) ?? []
        // 带「别记录」标记的不再读具体内容，省得读大图
        if types.contains(where: ClipboardFilter.skipTypes.contains) {
            return PasteboardSnapshot(types: types, string: nil, rtf: nil, png: nil, fileURLs: [], sourceBundleID: nil)
        }
        let files = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let string = pb.string(forType: .string)
        let hasText = !(string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // 有文字或文件时不读图片（存的时候也是它们优先）；图片先看字节数，超限不转换
        var png: Data?, rawTIFF: Data?
        if !hasText, files.isEmpty {
            png = pb.data(forType: .png).flatMap { $0.count <= ClipboardFilter.maxImageBytes ? $0 : nil }
            if png == nil, let tiff = pb.data(forType: .tiff), tiff.count <= ClipboardFilter.maxImageBytes {
                if convertTIFF { png = Self.png(fromTIFF: tiff) } else { rawTIFF = tiff }
            }
        }
        // 富文本和纯文本一样限 1 MB，超了只存纯文本
        let rtf = pb.data(forType: .rtf).flatMap { $0.count <= ClipboardStore.maxTextBytes ? $0 : nil }
        return PasteboardSnapshot(types: types, string: string, rtf: rtf,
                                  png: png, fileURLs: files,
                                  sourceBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier, tiff: rawTIFF)
    }
}
