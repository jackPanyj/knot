import AppKit
import CoreText
import ImageIO

/// 把剪贴板内容贴到屏幕（像 Snipaste 的 F3）：图片原样贴；纯颜色值贴成色块；其他文字渲染成一张卡片
enum ClipboardPin {
    enum Content: Equatable {
        case image(CGImage, CGFloat)
        case color(RGBA, String)
        case text(String)
    }

    /// 文字卡最宽 / 最高（点）
    static let maxTextWidth: CGFloat = 520
    static let maxTextHeight: CGFloat = 700

    // MARK: 判断内容

    static func content(of s: PasteboardSnapshot) -> Content? {
        if let png = s.png, let img = decode(png) { return .image(img.0, img.1) }
        guard let text = s.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let c = color(from: text) { return .color(c, text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return .text(text)
    }

    static func content(of item: ClipboardItem) -> Content? {
        switch item.kind {
        case .image:
            guard let path = item.payloadPath, let data = FileManager.default.contents(atPath: path), let img = decode(data) else { return nil }
            return .image(img.0, img.1)
        case .files:
            // 直接按文件读：不是图片的（几个 GB 的视频）只看一眼文件头，不整个读进内存
            if let url = item.fileURLs.first, let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = decode(src) { return .image(img.0, img.1) }
            return item.text.isEmpty ? nil : .text(item.text)
        case .text, .richText:
            return content(of: PasteboardSnapshot(types: [], string: item.text, rtf: nil, png: nil, fileURLs: [], sourceBundleID: nil))
        }
    }

    /// 图片数据 → (图, 缩放)；有 DPI 信息按 DPI 算（Retina 截图是 144 DPI = 2 倍）
    static func decode(_ data: Data) -> (CGImage, CGFloat)? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(decode)
    }

    private static func decode(_ src: CGImageSource) -> (CGImage, CGFloat)? {
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let dpi = (props?[kCGImagePropertyDPIWidth] as? Double) ?? 72
        return (img, max(1, CGFloat(dpi / 72).rounded()))
    }

    /// "#RGB" / "#RRGGBB" / "#RRGGBBAA" / "rgb(r, g, b)" / "rgba(r, g, b, a)"；不是纯颜色值返回 nil
    static func color(from raw: String) -> RGBA? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            guard [3, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit), let v = UInt64(hex, radix: 16) else { return nil }
            switch hex.count {
            case 3:
                let r = (v >> 8) & 0xF, g = (v >> 4) & 0xF, b = v & 0xF
                return RGBA(hex: UInt32((r * 17) << 16 | (g * 17) << 8 | (b * 17)))
            case 6:
                return RGBA(hex: UInt32(v))
            default:
                var c = RGBA(hex: UInt32(v >> 8))
                c.a = CGFloat(v & 0xFF) / 255
                return c
            }
        }
        let lower = s.lowercased()
        guard lower.hasPrefix("rgb"), let open = lower.firstIndex(of: "("), lower.hasSuffix(")") else { return nil }
        let parts = lower[lower.index(after: open)..<lower.index(before: lower.endIndex)]
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        let rgb = parts.prefix(3).compactMap { Int($0) }.filter { (0...255).contains($0) }
        guard rgb.count == 3 else { return nil }
        var c = RGBA(hex: UInt32(rgb[0] << 16 | rgb[1] << 8 | rgb[2]))
        if parts.count == 4 { guard let a = Double(parts[3]), (0...1).contains(a) else { return nil }; c.a = CGFloat(a) }
        return c
    }

    // MARK: 渲染

    /// 渲染成 (图, 缩放)
    static func render(_ c: Content, scale: CGFloat) -> (CGImage, CGFloat) {
        switch c {
        case .image(let img, let s): (img, s)
        case .color(let rgba, let label): (renderColor(rgba, label: label, scale: scale), scale)
        case .text(let t): (renderText(t, scale: scale), scale)
        }
    }

    /// 白底黑字的卡片，最宽 520 点，太长的截断
    static func renderText(_ raw: String, scale: CGFloat) -> CGImage {
        let text = raw.count > 6000 ? String(raw.prefix(6000)) + "…" : raw
        let pad: CGFloat = 14
        let font = CTFontCreateUIFontForLanguage(.system, 14, nil) ?? CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        let attrs: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font,
                                                   .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1)]
        let str = NSAttributedString(string: text, attributes: attrs)
        let setter = CTFramesetterCreateWithAttributedString(str)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil,
                                                               CGSize(width: maxTextWidth - pad * 2, height: .greatestFiniteMagnitude), nil)
        let textW = min(ceil(fit.width), maxTextWidth - pad * 2), textH = min(ceil(fit.height), maxTextHeight - pad * 2)
        let size = CGSize(width: max(textW + pad * 2, 60), height: max(textH + pad * 2, 36))
        guard let ctx = context(size, scale: scale) else { return blank() }
        let card = CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), cornerWidth: 8, cornerHeight: 8, transform: nil)
        ctx.addPath(card); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
        ctx.addPath(card); ctx.setStrokeColor(CGColor(gray: 0.82, alpha: 1)); ctx.setLineWidth(1); ctx.strokePath()
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0),
                                             CGPath(rect: CGRect(x: pad, y: pad, width: textW + 1, height: textH), transform: nil), nil)
        CTFrameDraw(frame, ctx)
        return ctx.makeImage() ?? blank()
    }

    /// 上面一块颜色，下面写色值
    static func renderColor(_ c: RGBA, label: String, scale: CGFloat) -> CGImage {
        let size = CGSize(width: 180, height: 130)
        guard let ctx = context(size, scale: scale) else { return blank() }
        let card = CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.addPath(card); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
        ctx.saveGState(); ctx.addPath(card); ctx.clip()
        ctx.setFillColor(c.cgColor); ctx.fill(CGRect(x: 0, y: 36, width: size.width, height: size.height - 36))
        ctx.restoreGState()
        ctx.addPath(card); ctx.setStrokeColor(CGColor(gray: 0.82, alpha: 1)); ctx.setLineWidth(1); ctx.strokePath()
        let font = CTFontCreateUIFontForLanguage(.userFixedPitch, 13, nil) ?? CTFontCreateWithName("Menlo" as CFString, 13, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: [
            .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.15, alpha: 1)]))
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: (size.width - CGFloat(w)) / 2, y: 13)
        CTLineDraw(line, ctx)
        return ctx.makeImage() ?? blank()
    }

    private static func context(_ size: CGSize, scale: CGFloat) -> CGContext? {
        let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.scaleBy(x: scale, y: scale)
        return ctx
    }

    private static func blank() -> CGImage {
        CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    // MARK: 贴出去

    /// 贴到鼠标所在位置（中心对准鼠标），太大的图缩小到屏幕 70% 以内
    @MainActor
    static func pin(_ c: Content) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var (img, scale) = render(c, scale: screen?.backingScaleFactor ?? 2)
        let fit = max(CGFloat(img.width) / scale / (vf.width * 0.7), CGFloat(img.height) / scale / (vf.height * 0.7), 1)
        scale *= fit
        let size = CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)
        let x = min(max(mouse.x - size.width / 2, vf.minX), vf.maxX - size.width)
        let y = min(max(mouse.y - size.height / 2, vf.minY), vf.maxY - size.height)
        PinWindow.pin(img, scale: scale, at: CGRect(origin: CGPoint(x: x, y: y), size: size))
        _ = img
    }

    /// 读当前剪贴板贴到屏幕；没有能贴的东西返回 false
    @MainActor @discardableResult
    static func pinCurrentPasteboard() -> Bool {
        let pb = NSPasteboard.general
        var png = pb.data(forType: .png)
        if png == nil, let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) {
            png = rep.representation(using: .png, properties: [:])
        }
        let snap = PasteboardSnapshot(types: [], string: pb.string(forType: .string), rtf: nil, png: png, fileURLs: [], sourceBundleID: nil)
        guard let c = content(of: snap) else { return false }
        pin(c)
        return true
    }
}
