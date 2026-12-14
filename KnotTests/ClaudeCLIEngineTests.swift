import Testing
import Foundation
@testable import Knot

struct ClaudeCLIEngineTests {
    @Test func argumentsContainIsolationFlags() {
        let args = ClaudeCLIEngine.arguments(model: "haiku", system: "S", text: "T")
        #expect(args.first == "-p")
        for flag in ["--strict-mcp-config", "--no-session-persistence", "--include-partial-messages", "--verbose"] {
            #expect(args.contains(flag))
        }
        #expect(args.contains(["--tools", ""]))
        #expect(args.contains(["--setting-sources", ""]))
        #expect(args.contains(["--output-format", "stream-json"]))
        #expect(args.contains(["--model", "haiku"]))
        #expect(args.contains(["--system-prompt", "S"]))
        #expect(args.last == "T")
    }

    @Test func textStartingWithDashIsNotTreatedAsFlag() {
        let args = ClaudeCLIEngine.arguments(model: "haiku", system: "S", text: "--help me")
        #expect(args.suffix(2) == ["--", "--help me"])
    }

    @Test func missingBinaryReportsError() async {
        let engine = ClaudeCLIEngine(binaryPath: "/nonexistent/claude", model: "haiku")
        await #expect {
            for try await _ in engine.translate("hi", from: nil, to: Locale.Language(identifier: "zh-Hans")) {}
        } throws: { error in
            "\(error)".contains("/nonexistent/claude")
        }
    }

    @Test func timeoutReportsError() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("slow-\(UUID().uuidString).sh")
        try "#!/bin/sh\nsleep 5\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        var engine = ClaudeCLIEngine(binaryPath: script.path, model: "haiku")
        engine.timeout = .seconds(1)
        let start = Date()
        await #expect(throws: TranslationError.timeout) {
            for try await _ in engine.translate("hi", from: nil, to: Locale.Language(identifier: "zh-Hans")) {}
        }
        #expect(Date().timeIntervalSince(start) < 3)
    }
}

struct ClaudeCLIEngineExitTests {
    @Test func silentNonZeroExitReportsErrorWithoutCrash() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("fail-\(UUID().uuidString).sh")
        try "#!/bin/sh\nexit 3\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        for _ in 0..<20 {
            let engine = ClaudeCLIEngine(binaryPath: script.path, model: "haiku")
            await #expect {
                for try await _ in engine.translate("hi", from: nil, to: Locale.Language(identifier: "zh-Hans")) {}
            } throws: { "\($0)".contains("3") }
        }
    }
}
