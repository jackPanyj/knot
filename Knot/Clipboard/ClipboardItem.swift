import Foundation

/// 读剪贴板时拍下的一份快照（纯数据，方便测试）
struct PasteboardSnapshot: Sendable {
    var types: [String]
    var string: String?
    var rtf: Data?
    var png: Data?
    var fileURLs: [URL]
    var sourceBundleID: String?
    /// 只有 TIFF 的图（还没转成 PNG）
    var tiff: Data? = nil
}

/// 剪贴板历史里的一条记录
struct ClipboardItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case text, richText, image, files }

    var id: Int64
    var kind: Kind
    /// 列表显示和搜索用的文字（图片为空，文件为路径）
    var text: String
    /// 图片 PNG 或 RTF 的文件路径
    var payloadPath: String?
    var fileURLs: [URL]
    var sourceBundleID: String?
    var contentHash: String
    var createdAt: Date
    var lastUsedAt: Date
    var pinned: Bool
}
