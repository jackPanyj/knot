import CoreGraphics
import Foundation
import Vision

/// 系统自带文字识别（离线）
enum TextRecognizer {
    static func recognize(_ image: CGImage) async throws -> String {
        guard #available(macOS 15, *) else { return try legacy(image) }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en", "ja", "ko"].map { Locale.Language(identifier: $0) }
        let observations = try await request.perform(on: image)
        // 从上到下、从左到右
        let sorted = observations.sorted {
            let a = $0.boundingBox.cgRect, b = $1.boundingBox.cgRect
            if abs(a.midY - b.midY) > min(a.height, b.height) / 2 { return a.midY > b.midY }
            return a.minX < b.minX
        }
        return sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// macOS 14：老接口 VNRecognizeTextRequest，结果一样
    static func legacy(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US", "ja-JP", "ko-KR"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let sorted = (request.results ?? []).sorted {
            let a = $0.boundingBox, b = $1.boundingBox
            if abs(a.midY - b.midY) > min(a.height, b.height) / 2 { return a.midY > b.midY }
            return a.minX < b.minX
        }
        return sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
