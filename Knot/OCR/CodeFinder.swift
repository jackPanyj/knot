import Foundation
import Vision

/// 识别结果里能点的东西：文字里的链接、图里的二维码 / 条形码
struct Finding: Equatable, Hashable, Sendable {
    enum Kind: Sendable { case link, code, otp }
    let kind: Kind
    /// 显示和复制用的原文
    let text: String
    /// 能直接打开的网址；只能复制的为 nil
    let url: URL?
}

enum CodeFinder {
    /// 图里的二维码、条形码内容（去重，按找到的顺序）
    static func codes(in image: CGImage) -> [String] {
        let req = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([req])
        var out: [String] = []
        for r in req.results ?? [] {
            if let s = r.payloadStringValue, !s.isEmpty, !out.contains(s) { out.append(s) }
        }
        return out
    }

    /// 二维码在前（两步验证的单独标出来），文字里的链接在后；同一个网址只列一次
    static func findings(text: String, codes: [String]) -> [Finding] {
        var out: [Finding] = codes.map { c in
            let lower = c.lowercased()
            if lower.hasPrefix("otpauth://") || lower.hasPrefix("otpauth-migration://") { return Finding(kind: .otp, text: c, url: nil) }
            return Finding(kind: .code, text: c, url: openable(c))
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for m in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = m.url, let r = Range(m.range, in: text), !out.contains(where: { $0.url == url }) else { continue }
                out.append(Finding(kind: .link, text: String(text[r]), url: url))
            }
        }
        return out
    }

    /// 扫码结果里能显示原文的部分：两步验证的内容带密钥，不放进文字框
    static func visibleText(codes: [String]) -> String {
        findings(text: "", codes: codes).filter { $0.kind != .otp }.map(\.text).joined(separator: "\n")
    }

    /// 能直接打开的网址（网页、邮件、电话等）；Wi-Fi 信息、普通文字返回 nil
    static func openable(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "tel", "sms", "facetime"].contains(scheme) else { return nil }
        return url
    }
}
