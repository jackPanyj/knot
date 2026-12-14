import Foundation

/// 各服务流式输出的逐行解析（纯函数，方便测试）
enum StreamParsers {
    private static func sseJSON(_ line: String) -> [String: Any]? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", let data = payload.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func openAIDelta(fromSSELine line: String) -> String? {
        guard let obj = sseJSON(line), let choices = obj["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any] else { return nil }
        return delta["content"] as? String
    }

    static func openAIError(fromSSELine line: String) -> String? {
        (sseJSON(line)?["error"] as? [String: Any])?["message"] as? String
    }

    static func anthropicDelta(fromSSELine line: String) -> String? {
        guard let obj = sseJSON(line), obj["type"] as? String == "content_block_delta",
              let delta = obj["delta"] as? [String: Any] else { return nil }
        return delta["text"] as? String
    }

    static func anthropicError(fromSSELine line: String) -> String? {
        guard let obj = sseJSON(line), obj["type"] as? String == "error" else { return nil }
        return (obj["error"] as? [String: Any])?["message"] as? String
    }

    private static func json(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// claude -p --output-format stream-json --include-partial-messages 的文字增量
    static func claudeCLIDelta(fromJSONLine line: String) -> String? {
        guard let obj = json(line), obj["type"] as? String == "stream_event",
              let event = obj["event"] as? [String: Any], event["type"] as? String == "content_block_delta",
              let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta" else { return nil }
        return delta["text"] as? String
    }

    /// 最后一行 result：成功时是完整译文，失败时是错误信息
    static func claudeCLIResult(fromJSONLine line: String) -> (text: String?, isError: Bool)? {
        guard let obj = json(line), obj["type"] as? String == "result" else { return nil }
        let isError = (obj["is_error"] as? Bool) ?? (obj["subtype"] as? String != "success")
        return (obj["result"] as? String, isError)
    }
}
