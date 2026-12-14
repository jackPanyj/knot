import Testing
import Foundation
@testable import Knot

struct StreamParsersTests {
    @Test func openAIDelta() {
        let line = #"data: {"id":"x","choices":[{"index":0,"delta":{"content":"你好"}}]}"#
        #expect(StreamParsers.openAIDelta(fromSSELine: line) == "你好")
        #expect(StreamParsers.openAIDelta(fromSSELine: "data: [DONE]") == nil)
        #expect(StreamParsers.openAIDelta(fromSSELine: ": keep-alive") == nil)
        #expect(StreamParsers.openAIDelta(fromSSELine: #"data: {"choices":[{"delta":{"role":"assistant"}}]}"#) == nil)
    }

    @Test func openAIErrorIsSurfaced() {
        let line = #"data: {"error":{"message":"Invalid API key"}}"#
        #expect(StreamParsers.openAIError(fromSSELine: line) == "Invalid API key")
    }

    @Test func anthropicDelta() {
        let line = #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"早上好"}}"#
        #expect(StreamParsers.anthropicDelta(fromSSELine: line) == "早上好")
        #expect(StreamParsers.anthropicDelta(fromSSELine: #"data: {"type":"message_stop"}"#) == nil)
        #expect(StreamParsers.anthropicDelta(fromSSELine: "event: content_block_delta") == nil)
    }

    @Test func anthropicErrorIsSurfaced() {
        let line = #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        #expect(StreamParsers.anthropicError(fromSSELine: line) == "Overloaded")
    }

    @Test func claudeCLIFixtureReassembles() throws {
        let url = try #require(Bundle(for: FixtureAnchor.self).url(forResource: "claude-stream", withExtension: "jsonl"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        var text = ""
        var final: (text: String?, isError: Bool)?
        for line in lines {
            if let d = StreamParsers.claudeCLIDelta(fromJSONLine: line) { text += d }
            if let r = StreamParsers.claudeCLIResult(fromJSONLine: line) { final = r }
        }
        #expect(text == "早上好。你今天怎么样？")
        #expect(final?.text == text)
        #expect(final?.isError == false)
    }

    @Test func claudeCLIErrorResult() {
        let line = #"{"type":"result","subtype":"error_during_execution","is_error":true,"result":"Not logged in"}"#
        let r = StreamParsers.claudeCLIResult(fromJSONLine: line)
        #expect(r?.isError == true)
        #expect(r?.text == "Not logged in")
    }
}

final class FixtureAnchor {}
