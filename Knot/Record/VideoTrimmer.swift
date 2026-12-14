import AVFoundation

/// 剪掉录屏的头尾：导出到同目录的临时文件，再替换原文件
enum VideoTrimmer {
    enum TrimError: LocalizedError {
        case exportFailed(String)
        var errorDescription: String? { if case .exportFailed(let m) = self { String(localized: "剪辑失败：\(m)") } else { nil } }
    }

    /// 剪辑条两头的位置 → 要保留的范围；没动过（或等于整段）返回 nil
    static func range(start: CMTime, end: CMTime, duration: CMTime) -> CMTimeRange? {
        let s = start.isValid && start.isNumeric ? max(start, .zero) : .zero
        let e = end.isValid && end.isNumeric ? min(end, duration) : duration
        guard e > s else { return nil }
        let keep = CMTimeRange(start: s, end: e)
        return keep.start == .zero && keep.end == duration ? nil : keep
    }

    static func trim(_ url: URL, range: CMTimeRange) async throws {
        let asset = AVURLAsset(url: url)
        // 重新编码（不是直接拷贝），剪的位置才准，不会吸到关键帧上
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw TrimError.exportFailed(String(localized: "不支持这个文件"))
        }
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
        session.timeRange = range
        do {
            try await session.export(to: tmp, as: .mp4)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw TrimError.exportFailed(error.localizedDescription)
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    }
}
