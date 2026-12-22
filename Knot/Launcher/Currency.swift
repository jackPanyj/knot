import Foundation

/// 启动器里的货币换算：「100 usd」「100 美元 换成 港币」「3万日元转人民币」「$25」
struct CurrencyQuery: Equatable {
    var amount: Double
    var from: String
    var to: String?

    /// 没写目标货币时：人民币换美元，其他换人民币
    var target: String { to ?? (from == "CNY" ? "USD" : "CNY") }

    static let aliases: [String: String] = {
        let table: [String: [String]] = [
            "USD": ["usd", "$", "美元", "美金", "刀", "dollar", "dollars"],
            "CNY": ["cny", "rmb", "¥", "￥", "人民币", "元", "块", "yuan"],
            "HKD": ["hkd", "港币", "港元", "港纸"],
            "JPY": ["jpy", "日元", "円", "日币", "yen"],
            "EUR": ["eur", "€", "欧元", "euro", "euros"],
            "GBP": ["gbp", "£", "英镑"],
            "KRW": ["krw", "韩元", "韩币"],
            "TWD": ["twd", "台币", "新台币"],
            "SGD": ["sgd", "新币", "新加坡元"],
            "AUD": ["aud", "澳元", "澳币"],
            "CAD": ["cad", "加元", "加币"],
            "NZD": ["nzd", "纽元", "新西兰元"],
            "CHF": ["chf", "瑞郎", "瑞士法郎"],
            "THB": ["thb", "泰铢"],
            "MYR": ["myr", "马币", "林吉特"],
            "MOP": ["mop", "澳门币", "澳门元"],
            "INR": ["inr", "卢比"],
            "RUB": ["rub", "卢布"],
            "VND": ["vnd", "越南盾"],
            "PHP": ["php", "比索"],
        ]
        var out: [String: String] = [:]
        for (code, names) in table { for n in names { out[n] = code } }
        return out
    }()

    static let chineseName: [String: String] = [
        "USD": "美元", "CNY": "人民币", "HKD": "港币", "JPY": "日元", "EUR": "欧元", "GBP": "英镑", "KRW": "韩元", "TWD": "新台币",
        "SGD": "新加坡元", "AUD": "澳元", "CAD": "加元", "NZD": "新西兰元", "CHF": "瑞士法郎", "THB": "泰铢", "MYR": "马币",
        "MOP": "澳门币", "INR": "卢比", "RUB": "卢布", "VND": "越南盾", "PHP": "比索",
    ]

    /// 界面上显示的货币名：中文界面用上面的叫法，其他语言用系统的（US Dollar 等）
    static func displayName(_ code: String) -> String {
        if (Bundle.main.preferredLocalizations.first ?? "zh").hasPrefix("zh") { return chineseName[code] ?? code }
        return Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").localizedString(forCurrencyCode: code) ?? code
    }

    private static let regex = try! NSRegularExpression(pattern:
        #"^([$¥￥€£])?([0-9]+(?:\.[0-9]+)?)(k(?!rw)|w|万|千)?([a-z\x{4e00}-\x{9fff}$¥￥€£円]+?)?(?:(?:to|in|=|->|→|转成|转|换成|兑换|兑|换)([a-z\x{4e00}-\x{9fff}$¥￥€£円]+))?$"#)

    /// 前面写了符号的（$100 to cny）：后面直接是目标货币，不能把 to 当成货币名的一部分
    private static let symbolRegex = try! NSRegularExpression(pattern:
        #"^([$¥￥€£])([0-9]+(?:\.[0-9]+)?)(k|w|万|千)?()(?:to|in|=|->|→|转成|转|换成|兑换|兑|换)([a-z\x{4e00}-\x{9fff}$¥￥€£円]+)$"#)

    static func parse(_ input: String) -> CurrencyQuery? {
        // 去掉空格和数字里的千分位逗号
        let s = input.lowercased().replacingOccurrences(of: #"(?<=\d),(?=\d{3})"#, with: "", options: .regularExpression)
            .filter { !$0.isWhitespace }
        let ns = s as NSString
        let all = NSRange(location: 0, length: ns.length)
        guard let m = symbolRegex.firstMatch(in: s, range: all) ?? regex.firstMatch(in: s, range: all) else { return nil }
        func group(_ i: Int) -> String? {
            let r = m.range(at: i)
            return r.location == NSNotFound || r.length == 0 ? nil : ns.substring(with: r)
        }
        guard var amount = group(2).flatMap(Double.init) else { return nil }
        switch group(3) {
        case "k", "千": amount *= 1000
        case "w", "万": amount *= 10000
        default: break
        }
        let prefix = group(1).flatMap { aliases[$0] }
        let suffix = group(4).map { aliases[$0] }
        if let suffix, suffix == nil { return nil } // 写了货币但不认识
        guard let from = prefix ?? suffix ?? nil else { return nil }
        var to: String?
        if let t = group(5) {
            guard let code = aliases[t] else { return nil }
            to = code
        }
        return CurrencyQuery(amount: amount, from: from, to: to)
    }
}

/// 汇率：以美元为基准，open.er-api.com 每天更新一次，免 key
struct CurrencyRates: Equatable, Codable, Sendable {
    var rates: [String: Double]
    var updated: Date
    /// 本机什么时候取的（接口一天才更新一次，updated 常常是十几个小时前，不能拿它判断该不该再取）
    var fetched: Date? = nil

    func isStale(now: Date) -> Bool { now.timeIntervalSince(fetched ?? updated) >= 6 * 3600 }

    static let url = URL(string: "https://open.er-api.com/v6/latest/USD")!
    static let zeroDecimal: Set<String> = ["JPY", "KRW", "VND"]

    static func parse(_ data: Data) throws -> CurrencyRates {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["result"] as? String == "success",
              let raw = obj["rates"] as? [String: Any] else {
            throw WidgetError.message("汇率接口返回错误")
        }
        var rates: [String: Double] = [:]
        for (k, v) in raw { if let n = v as? NSNumber { rates[k] = n.doubleValue } }
        let t = (obj["time_last_update_unix"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970
        return CurrencyRates(rates: rates, updated: Date(timeIntervalSince1970: t))
    }

    func convert(_ amount: Double, from: String, to: String) -> Double? {
        guard let a = rates[from], let b = rates[to], a > 0 else { return nil }
        return amount / a * b
    }

    static func format(_ v: Double, code: String) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        if zeroDecimal.contains(code) {
            f.maximumFractionDigits = 0
        } else if abs(v) < 1 {
            f.usesSignificantDigits = true
            f.maximumSignificantDigits = 3
        } else {
            f.minimumFractionDigits = 2
            f.maximumFractionDigits = 2
        }
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
}

/// 启动器里显示的一条换算结果
struct CurrencyResult: Equatable {
    var amountText: String
    var from: String
    var to: String
    /// 没有汇率时为 nil（正在加载）
    var resultText: String?
    var rateText: String?

    init(query: CurrencyQuery, rates: CurrencyRates?) {
        from = query.from
        to = query.target
        // 输入的是整数就不显示 .00
        amountText = query.amount == query.amount.rounded() ? Calculator.format(query.amount) : CurrencyRates.format(query.amount, code: from)
        if let rates, let v = rates.convert(query.amount, from: from, to: to), let one = rates.convert(1, from: from, to: to) {
            resultText = CurrencyRates.format(v, code: to)
            let f = DateFormatter()
            f.dateFormat = "MM-dd HH:mm"
            let rate = String(format: one < 0.01 ? "%.6f" : "%.4f", one)
            let updated = f.string(from: rates.updated)
            rateText = String(localized: "1 \(from) = \(rate) \(to) · 汇率更新于 \(updated)")
        }
    }
}

/// 汇率缓存：存在 Application Support，过 6 小时再取
@MainActor
final class CurrencyRateStore {
    private(set) var rates: CurrencyRates?
    private var loading = false
    private let file = AppPaths.support.appendingPathComponent("rates.json")
    var onUpdate: ((CurrencyRates) -> Void)?

    init() {
        if let d = try? Data(contentsOf: file) { rates = try? JSONDecoder().decode(CurrencyRates.self, from: d) }
    }

    func refreshIfStale() {
        if let rates, !rates.isStale(now: Date()) { return }
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            guard let (data, _) = try? await URLSession.shared.data(from: CurrencyRates.url),
                  var r = try? CurrencyRates.parse(data) else { return }
            r.fetched = Date()
            rates = r
            try? JSONEncoder().encode(r).write(to: file)
            onUpdate?(r)
        }
    }
}
