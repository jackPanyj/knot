import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 截图的复制和保存
enum CaptureExporter {
    static func fileName(at date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return String(localized: "截图 \(f.string(from: date)).png")
    }

    /// 存成 PNG；重名时加 " 2"、" 3"……
    static func save(_ image: CGImage, to dir: URL, at date: Date, scale: CGFloat = 1) throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = fileName(at: date)
        let stem = (name as NSString).deletingPathExtension
        var url = dir.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(stem) \(n).png")
            n += 1
        }
        try png(image, scale: scale).write(to: url)
        return url
    }

    /// PNG 带 DPI（72 × scale），粘贴 / 打开时按点尺寸显示，不会变成两倍大
    static func png(_ image: CGImage, scale: CGFloat) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let dpi = 72 * scale
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    @MainActor
    static func copy(_ image: CGImage, scale: CGFloat) {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let item = NSPasteboardItem()
        if let png = try? png(image, scale: scale) { item.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item])
    }
}
