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

    /// 能直接改内容的：文字、链接
    var isEditable: Bool { kind == .text || kind == .richText }

    /// 整条就是一个颜色值（列表里显示成色块）
    var color: RGBA? { isEditable ? ColorText.parse(text) : nil }

    var category: ClipboardCategory {
        switch kind {
        case .image: .image
        case .files: .files
        case .text, .richText: ClipboardCategory.isLink(text) ? .link : .text
        }
    }
}

/// 剪贴板面板里按类型过滤
enum ClipboardCategory: CaseIterable, Sendable {
    case all, text, link, image, files

    var title: String {
        switch self {
        case .all: String(localized: "全部")
        case .text: String(localized: "文字")
        case .link: String(localized: "链接")
        case .image: String(localized: "图片")
        case .files: String(localized: "文件")
        }
    }

    /// 往后（1）或往前（-1）换一个，到头绕回来
    func next(_ delta: Int) -> ClipboardCategory {
        let all = Self.allCases, n = all.count
        return all[((all.firstIndex(of: self)! + delta) % n + n) % n]
    }

    /// 比这更长的不当网址看（过滤时每条都要判断一次，别为超长文字费时间）
    static let maxLinkBytes = 8192

    /// 整条就是一个网址
    static func isLink(_ text: String) -> Bool {
        guard text.utf8.count <= maxLinkBytes else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(where: \.isWhitespace), let url = URL(string: t), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host?.isEmpty == false
    }
}
