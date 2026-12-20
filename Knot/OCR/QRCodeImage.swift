import CoreImage
import CoreImage.CIFilterBuiltins

/// 生成二维码图片：黑白、四周留 4 格白边，边长至少 pixels 像素
enum QRCodeImage {
    /// 空的、或者太长装不下（二维码最多两千多个字节）返回 nil
    static func make(_ text: String, pixels: Int) -> CGImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        // 软件渲染：二维码很小，不用为它起显卡上下文
        let ci = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
        guard let modules = ci.createCGImage(output, from: output.extent) else { return nil }
        let margin = 4
        let side = modules.width + margin * 2
        let scale = max(1, Int((Double(pixels) / Double(side)).rounded(.up)))
        let px = side * scale
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
        ctx.interpolationQuality = .none
        ctx.draw(modules, in: CGRect(x: margin * scale, y: margin * scale, width: modules.width * scale, height: modules.height * scale))
        return ctx.makeImage()
    }
}
