import AppKit
import AVFoundation

/// 录屏时的摄像头小窗：圆形，放在录制区域里的右下角（在区域里才会被录进去），可以拖动
@MainActor
final class WebcamBubble: NSPanel {
    private let session = AVCaptureSession()

    /// 区域里的右下角，留 16pt；直径约为短边的 28%，限制在 96~180；区域太小放不下返回 nil
    nonisolated static func frame(in selection: CGRect) -> CGRect? {
        let d = min(180, max(96, (min(selection.width, selection.height) * 0.28).rounded()))
        guard d + 32 <= min(selection.width, selection.height) else { return nil }
        return CGRect(x: selection.maxX - 16 - d, y: selection.minY + 16, width: d, height: d)
    }

    /// 没有摄像头 / 没给权限 / 区域太小时返回 nil
    static func show(in selection: CGRect) async -> WebcamBubble? {
        guard let frame = frame(in: selection) else { return nil }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: guard await AVCaptureDevice.requestAccess(for: .video) else { return nil }
        default: return nil
        }
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        let bubble = WebcamBubble(frame: frame, input: input)
        bubble.orderFrontRegardless()
        return bubble
    }

    private init(frame: CGRect, input: AVCaptureDeviceInput) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .screenSaver
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        if session.canAddInput(input) { session.addInput(input) }
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.connection?.automaticallyAdjustsVideoMirroring = false
        preview.connection?.isVideoMirrored = true     // 像照镜子
        let v = NSView(frame: CGRect(origin: .zero, size: frame.size))
        v.wantsLayer = true
        v.layer?.cornerRadius = frame.width / 2
        v.layer?.masksToBounds = true
        v.layer?.borderWidth = 2
        v.layer?.borderColor = NSColor.white.withAlphaComponent(0.85).cgColor
        preview.frame = v.bounds
        v.layer?.addSublayer(preview)
        contentView = v
        // startRunning 会卡一下，放到后台线程
        nonisolated(unsafe) let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    override func close() {
        nonisolated(unsafe) let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
        super.close()
    }
}
