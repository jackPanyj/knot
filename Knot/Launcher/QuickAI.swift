import Foundation

/// 启动器里问 AI 的一段对话（可以连续追问）
struct QuickAIState {
    enum State: Equatable { case loading, done, failed(String) }

    struct Turn: Equatable {
        var question: String
        var answer = ""
        var state: State = .loading
    }

    var turns: [Turn] = []
    var modelTitle = ""
    var task: Task<Void, Never>?

    /// 第一个问题（回答页路由用它当标识）
    var question: String { turns.first?.question ?? "" }
    var answer: String { turns.last?.answer ?? "" }
    var state: State {
        get { turns.last?.state ?? .done }
        set { if !turns.isEmpty { turns[turns.count - 1].state = newValue } }
    }
    var isLoading: Bool { state == .loading }

    /// 已经有回答的轮次，追问时作为上下文发出去
    var history: [AIClient.Turn] {
        turns.filter { !$0.answer.isEmpty && $0.state != .loading }.map { AIClient.Turn(question: $0.question, answer: $0.answer) }
    }

    mutating func cancel() {
        task?.cancel()
        task = nil
        if state == .loading { state = answer.isEmpty ? .failed(String(localized: "已停止")) : .done }
    }

    static let basePrompt = """
    You are a concise assistant inside a macOS launcher. Answer in the language the user writes in \
    unless the user's rules below say otherwise. Be direct and brief; use short paragraphs or lists, \
    and fenced code blocks only when code is needed.
    """

    static var systemPrompt: String { basePrompt }

    /// 基础提示词 + 用户自己的规则 + （可选）整份 CLAUDE.md
    static func systemPrompt(instructions: String, claudeMD: String?) -> String {
        var p = basePrompt
        let rules = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rules.isEmpty { p += "\n\nThe user's rules (always follow them):\n" + rules }
        if let md = claudeMD?.trimmingCharacters(in: .whitespacesAndNewlines), !md.isEmpty {
            p += "\n\nThe user's personal instructions file (~/.claude/CLAUDE.md), for background and preferences:\n<claude_md>\n" + md + "\n</claude_md>"
        }
        return p
    }
}
