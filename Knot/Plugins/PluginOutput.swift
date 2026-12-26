import SwiftUI

/// 插件输出的 JSON（格式说明见 Resources/DefaultWidgets/README.md）
struct PluginOutput: Codable, Equatable, Sendable {
    var title: String
    var icon: String?
    var tint: String?
    var pages: [Page]
    var detail: Detail?
    var open: URL?
    /// 卡片右上角的字（目前只有「AI 额度」用；插件不写）
    var trailing: String?
    /// 卡片标题旁的小标签（目前只有「AI 额度」的周榜名次用；插件不写）
    var badge: String?

    struct Point: Codable, Equatable, Sendable {
        var label: String
        var value: Double
        var display: String?
    }

    struct Chart: Codable, Equatable, Sendable {
        var points: [Point]
        /// 画日均虚线（不含最后一个点）
        var average: Bool?
        /// 日均的文字（不写就用 unit 拼）
        var averageText: String?
        /// 悬停和日均的前缀单位，如 "$"；或后缀，如 " 人"
        var unit: String?
        var unitSuffix: String?
    }

    struct Stat: Codable, Equatable, Sendable {
        var text: String
        var subtitle: String?
    }

    struct Row: Codable, Equatable, Sendable {
        var label: String
        var value: String
        var detail: String?
        var progress: Double?
        var tint: String?
    }

    struct Page: Codable, Equatable, Sendable {
        var title: String?
        var icon: String?
        var tint: String?
        /// 右上角的字
        var value: String?
        var chart: Chart?
        var stat: Stat?
        var rows: [Row]?
        /// 标题旁的小字（目前只有「AI 额度」标数据是几点的用；插件不写）
        var note: String? = nil
    }

    struct StatCell: Codable, Equatable, Sendable {
        var title: String
        var value: String
        var sub: String?
    }

    struct Table: Codable, Equatable, Sendable {
        var columns: [String]
        var rows: [[String]]
    }

    struct DetailItem: Codable, Equatable, Sendable {
        var title: String
        var subtitle: String?
        /// 标题旁的小标签，如「今天」
        var badge: String?
        /// 红色提醒
        var warning: String?
        var value: String?
        var tint: String?
        var stats: [StatCell]?
        var table: Table?
        var note: String?
    }

    struct Detail: Codable, Equatable, Sendable {
        var items: [DetailItem]
    }

    private enum Keys: String, CodingKey { case title, icon, tint, pages, detail, open, value, chart, stat, rows, trailing, badge }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        title = try c.decode(String.self, forKey: .title)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        tint = try c.decodeIfPresent(String.self, forKey: .tint)
        detail = try c.decodeIfPresent(Detail.self, forKey: .detail)
        open = try c.decodeIfPresent(String.self, forKey: .open).flatMap(URL.init(string:))
        trailing = try c.decodeIfPresent(String.self, forKey: .trailing)
        badge = try c.decodeIfPresent(String.self, forKey: .badge)
        if let pages = try c.decodeIfPresent([Page].self, forKey: .pages), !pages.isEmpty {
            self.pages = pages
        } else {
            // 只有一页时可以直接写在顶层
            self.pages = [Page(title: title, icon: nil, tint: nil, value: try c.decodeIfPresent(String.self, forKey: .value),
                               chart: try c.decodeIfPresent(Chart.self, forKey: .chart),
                               stat: try c.decodeIfPresent(Stat.self, forKey: .stat),
                               rows: try c.decodeIfPresent([Row].self, forKey: .rows))]
        }
    }

    /// 存缓存用（读回来走上面的 init(from:)）
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(icon, forKey: .icon)
        try c.encodeIfPresent(tint, forKey: .tint)
        try c.encode(pages, forKey: .pages)
        try c.encodeIfPresent(detail, forKey: .detail)
        try c.encodeIfPresent(open?.absoluteString, forKey: .open)
        try c.encodeIfPresent(trailing, forKey: .trailing)
        try c.encodeIfPresent(badge, forKey: .badge)
    }

    static func decode(_ data: Data) throws -> PluginOutput {
        do {
            return try JSONDecoder().decode(PluginOutput.self, from: data)
        } catch let DecodingError.keyNotFound(key, ctx) {
            let path = ([key] + ctx.codingPath).map(\.stringValue).reversed().joined(separator: ".")
            throw WidgetError.message(String(localized: "输出缺少字段 \(path) "))
        } catch let DecodingError.typeMismatch(_, ctx) {
            let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            throw WidgetError.message(String(localized: "字段类型不对：\(path)"))
        } catch {
            let head = String(decoding: data.prefix(80), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let shown = head.isEmpty ? String(localized: "（空）") : head
            throw WidgetError.message(String(localized: "输出不是 JSON：\(shown)"))
        }
    }
}

/// 颜色：系统颜色名或 #RRGGBB
enum PluginColor {
    static let named: [String: Color] = [
        "orange": .orange, "green": .green, "blue": .blue, "red": .red, "purple": .purple, "pink": .pink,
        "yellow": .yellow, "teal": .teal, "indigo": .indigo, "mint": .mint, "cyan": .cyan, "gray": .gray, "brown": .brown,
    ]

    static func parse(_ s: String?) -> Color? {
        guard let s = s?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
        if let c = named[s] { return c }
        guard s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
