import Foundation

/// Google 翻译网页版用的免费接口（不用 key）。不是官方开放接口，偶尔会被限流或改版，出错只影响这一张卡
struct GoogleTranslateEngine: TranslationEngine {
    /// 词性缩写（Google 按目标语言返回词性名：翻成中文时是「名词」，翻成英文时是「noun」）
    private static let posNames = ["noun": "n.", "verb": "v.", "adjective": "adj.", "adverb": "adv.", "preposition": "prep.",
                                   "pronoun": "pron.", "conjunction": "conj.", "interjection": "int.", "article": "art.",
                                   "abbreviation": "abbr.", "phrase": "phr.", "prefix": "pref.", "suffix": "suf.", "particle": "part.",
                                   "名词": "n.", "动词": "v.", "形容词": "adj.", "副词": "adv.", "介词": "prep.", "代词": "pron.",
                                   "连词": "conj.", "感叹词": "int.", "冠词": "art.", "缩写": "abbr.", "短语": "phr.", "前缀": "pref.",
                                   "后缀": "suf.", "助词": "part."]

    static func code(_ l: Locale.Language) -> String {
        if l.languageCode == .chinese { return l.script == .hanTraditional ? "zh-TW" : "zh-CN" }
        return l.languageCode?.identifier ?? l.minimalIdentifier
    }

    static func makeRequest(text: String, to: Locale.Language) -> URLRequest {
        var c = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        c.queryItems = [.init(name: "client", value: "gtx"), .init(name: "sl", value: "auto"), .init(name: "tl", value: code(to)),
                        .init(name: "dt", value: "t"), .init(name: "dt", value: "bd"), .init(name: "dj", value: "1")]
        var r = URLRequest(url: c.url!)
        r.httpMethod = "POST"
        r.timeoutInterval = 15
        r.setValue("application/x-www-form-urlencoded;charset=utf-8", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let q = text.addingPercentEncoding(withAllowedCharacters: allowed.subtracting(CharacterSet(charactersIn: "\u{80}"..."\u{10FFFF}"))) ?? ""
        r.httpBody = Data("q=\(q)".utf8)
        return r
    }

    /// 句子拼起来；单个词还会带词典（按词性列出常见译法）
    static func parse(_ data: Data) throws -> String {
        struct Resp: Decodable {
            struct Sentence: Decodable { var trans: String? }
            struct Dict: Decodable { var pos: String?; var terms: [String]? }
            var sentences: [Sentence]?
            var dict: [Dict]?
        }
        guard let r = try? JSONDecoder().decode(Resp.self, from: data), let sentences = r.sentences else {
            throw TranslationError.service(String(localized: "Google 翻译返回的不是预期格式（可能被限流）"))
        }
        var out = sentences.compactMap(\.trans).joined()
        let dict = (r.dict ?? []).compactMap { d -> String? in
            guard let terms = d.terms, !terms.isEmpty else { return nil }
            let pos = d.pos.flatMap { posNames[$0] ?? $0 } ?? ""
            let ascii = terms.allSatisfy { $0.unicodeScalars.allSatisfy(\.isASCII) }
            return (pos.isEmpty ? "" : pos + " ") + terms.prefix(5).joined(separator: ascii ? "; " : "；")
        }
        if !dict.isEmpty { out += "\n\n" + dict.joined(separator: "\n") }
        return out
    }

    /// 限流（429）时等一下再试一次，还不行才报错
    static func fetch(_ req: URLRequest, retryDelay: Duration = .milliseconds(800),
                      using load: @Sendable (URLRequest) async throws -> (Data, URLResponse)) async throws -> Data {
        for attempt in 0..<2 {
            let (data, resp) = try await load(req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            if code == 200 { return data }
            if code == 429, attempt == 0 { try await Task.sleep(for: retryDelay); continue }
            throw TranslationError.service(code == 429 ? String(localized: "Google 翻译限流了，稍后再试") : String(localized: "Google 翻译出错（\(code)）"))
        }
        throw TranslationError.service(String(localized: "Google 翻译限流了，稍后再试"))
    }

    func translate(_ text: String, from: Locale.Language?, to: Locale.Language) -> AsyncThrowingStream<String, Error> {
        let req = Self.makeRequest(text: text, to: to)
        return .single {
            try Self.parse(try await Self.fetch(req) { try await URLSession.shared.data(for: $0) })
        }
    }
}
