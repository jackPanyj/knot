import AppKit
import AVFoundation
import Vision

/// 用摄像头扫两步验证二维码（比如手机上谷歌验证器的「导出账号」二维码）。
/// 一次可以连续扫好几张，每扫到一张新的就交给 onFound，用户点「完成」关窗
@MainActor
final class CameraQRScanner: NSObject, NSWindowDelegate {
    private static var current: CameraQRScanner?

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "knot.qr.camera")
    private var window: NSWindow?
    private let label = NSTextField(labelWithString: "")
    private var seen = Set<String>()
    private var added = 0
    private var onFound: ([OTPAccount]) -> Int = { _ in 0 }

    /// onFound 返回实际新加了几个账号
    static func show(onFound: @escaping ([OTPAccount]) -> Int) async {
        current?.window?.close()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: guard await AVCaptureDevice.requestAccess(for: .video) else { return await denied() }
        default: return await denied()
        }
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device) else {
            let a = NSAlert()
            a.messageText = String(localized: "没有找到摄像头")
            await ModalAlert.show(a)
            return
        }
        let s = CameraQRScanner()
        s.onFound = onFound
        s.start(input: input)
        current = s
    }

    private static func denied() async {
        let a = NSAlert()
        a.messageText = String(localized: "Knot 没有摄像头权限")
        a.informativeText = String(localized: "到「系统设置 → 隐私与安全性 → 摄像头」里打开 Knot。")
        a.addButton(withTitle: String(localized: "打开系统设置"))
        a.addButton(withTitle: String(localized: "取消"))
        if await ModalAlert.show(a) == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func start(input: AVCaptureDeviceInput) {
        if session.canAddInput(input) { session.addInput(input) }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }

        let size = CGSize(width: 480, height: 400)
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = String(localized: "扫描两步验证二维码")
        w.isReleasedWhenClosed = false
        w.delegate = self
        let root = NSView(frame: CGRect(origin: .zero, size: size))
        let previewView = NSView(frame: CGRect(x: 0, y: 60, width: size.width, height: size.height - 60))
        previewView.wantsLayer = true
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = previewView.bounds
        previewView.layer?.addSublayer(preview)
        root.addSubview(previewView)
        label.stringValue = String(localized: "把二维码对准摄像头")
        label.frame = CGRect(x: 16, y: 20, width: size.width - 130, height: 20)
        root.addSubview(label)
        let done = NSButton(title: String(localized: "完成"), target: self, action: #selector(finish))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        done.frame = CGRect(x: size.width - 106, y: 14, width: 90, height: 30)
        root.addSubview(done)
        w.contentView = root
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        window = w
        nonisolated(unsafe) let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    @objc private func finish() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        nonisolated(unsafe) let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
        Self.current = nil
    }

    fileprivate func handle(_ payloads: [String]) {
        for p in payloads where !seen.contains(p) {
            seen.insert(p)
            let accounts = OTPImport.parse(p)
            if accounts.isEmpty {
                label.stringValue = String(localized: "这个二维码不是两步验证的")
                continue
            }
            added += onFound(accounts)
            label.stringValue = String(localized: "已添加 \(added) 个账号，可以接着扫下一张")
            NSSound(named: "Tink")?.play()
        }
    }
}

extension CameraQRScanner: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let req = VNDetectBarcodesRequest()
        req.symbologies = [.qr]
        try? VNImageRequestHandler(cvPixelBuffer: pixels).perform([req])
        let found = (req.results ?? []).compactMap(\.payloadStringValue)
        guard !found.isEmpty else { return }
        Task { @MainActor in self.handle(found) }
    }
}
