import Foundation

enum SSE {
    static func stream(_ req: URLRequest, delta: @escaping @Sendable (String) -> String?,
                       error: @escaping @Sendable (String) -> String?) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    var acc = ""
                    var errorBody = ""
                    for try await line in bytes.lines {
                        if status >= 400 { errorBody += line; continue }
                        if let msg = error(line) { throw TranslationError.service(msg) }
                        if let d = delta(line) { acc += d; continuation.yield(acc) }
                    }
                    if status >= 400 { throw TranslationError.service("HTTP \(status)：\(Self.message(fromErrorBody: errorBody))") }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func message(fromErrorBody body: String) -> String {
        if let data = body.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
        return String(body.prefix(200))
    }
}
