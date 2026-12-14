import SwiftUI

/// 启动器里问 AI 的回答页：一问一答往下排，新内容出来自动滚到底
struct QuickAIAnswerView: View {
    var ai: QuickAIState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(ai.turns.enumerated()), id: \.offset) { i, turn in
                        if i > 0 { Rectangle().fill(Color.primary.opacity(0.06)).frame(height: UIScale.s(1)).padding(.vertical, 4) }
                        TurnView(turn: turn)
                    }
                    Color.clear.frame(height: UIScale.s(1)).id("bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 16)
                .thinScroller()
            }
            .onChange(of: ai.answer) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: ai.turns.count) { _, _ in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
}

private struct TurnView: View {
    var turn: QuickAIState.Turn

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(turn.question)
                .font(.ks(size: 13)).foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            switch turn.state {
            case .failed(let msg) where turn.answer.isEmpty:
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.ks(size: 13)).foregroundStyle(.orange)
            default:
                if turn.answer.isEmpty {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("思考中…").foregroundStyle(.secondary) }
                        .font(.ks(size: 13))
                } else {
                    MarkdownText(turn.answer)
                    if case .failed(let msg) = turn.state {
                        Text(msg).font(.ks(size: 12)).foregroundStyle(.orange)
                    }
                }
            }
        }
    }
}

/// 按段落渲染：代码块用等宽字体，其他段落支持行内 Markdown（粗体、行内代码、链接）
struct MarkdownText: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(MarkdownBlocks.split(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .code(let code):
                    Text(code).font(.ks(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)))
                case .text(let t):
                    Text((try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t))
                        .font(.ks(size: 14)).lineSpacing(3)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

enum MarkdownBlocks {
    enum Block: Equatable { case text(String), code(String) }

    /// 按 ``` 切成文字段和代码段（流式输出时，没闭合的代码块也按代码显示）
    static func split(_ s: String) -> [Block] {
        var out: [Block] = []
        var buf: [Substring] = []
        var inCode = false
        func flush() {
            let joined = buf.joined(separator: "\n")
            if inCode { out.append(.code(joined)) }
            else if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out.append(.text(joined.trimmingCharacters(in: .newlines)))
            }
            buf = []
        }
        for line in s.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                flush()
                inCode.toggle()
            } else {
                buf.append(line)
            }
        }
        flush()
        return out
    }
}
