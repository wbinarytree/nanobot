import NanobotKit
import SwiftUI

struct TranscriptRowView: View {
    let row: TranscriptRow

    var body: some View {
        switch row.content {
        case .user(let text):
            HStack {
                Spacer(minLength: 48)
                Text(text)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.18), in: .rect(cornerRadius: 18))
            }
        case .assistant(let text):
            MarkdownText(text: text)
        case .reasoning(let text):
            ReasoningView(text: text)
        case .activity(let calls, let notes):
            ActivityView(calls: calls, notes: notes)
        case .fileEdits(let edits):
            FileEditsView(edits: edits)
        case .notice(let text):
            Label(text, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Fenced code renders as code; everything else uses Foundation's inline Markdown.
private struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .prose(let prose):
                    Text(Self.attributed(prose))
                        .textSelection(.enabled)
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    enum Block {
        case prose(String)
        case code(String)
    }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var lines: [Substring] = []
        var inCode = false
        func flush() {
            let joined = lines.joined(separator: "\n")
            if inCode {
                blocks.append(.code(joined))
            } else if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(.prose(joined.trimmingCharacters(in: .newlines)))
            }
            lines = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                flush()
                inCode.toggle()
            } else {
                lines.append(line)
            }
        }
        flush()
        return blocks
    }

    static func attributed(_ prose: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: prose, options: options)) ?? AttributedString(prose)
    }
}

private struct ReasoningView: View {
    let text: String
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Thinking", systemImage: "brain")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// One run of tool calls; collapses to a summary once nothing is running.
private struct ActivityView: View {
    let calls: [ToolCall]
    let notes: [String]
    @State private var isExpanded: Bool?

    var body: some View {
        DisclosureGroup(isExpanded: Binding(
            get: { isExpanded ?? isRunning },
            set: { isExpanded = $0 }
        )) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(calls) { call in
                    ToolCallRow(call: call)
                }
                ForEach(notes, id: \.self) { note in
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.top, 6)
        } label: {
            Label(summary, systemImage: isRunning ? "gearshape.2" : "checklist")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .symbolEffect(.rotate, isActive: isRunning)
        }
        .padding(10)
        .background(Color(.secondarySystemBackground).opacity(0.6), in: .rect(cornerRadius: 12))
    }

    private var isRunning: Bool { calls.contains { $0.state == .running } }

    private var summary: String {
        let failed = calls.filter { $0.state == .failed }.count
        if calls.isEmpty { return "Working" }
        if isRunning { return calls.last { $0.state == .running }.map { "\($0.label) \($0.detail)" } ?? "Working" }
        let noun = calls.count == 1 ? "tool call" : "tool calls"
        return failed > 0 ? "\(calls.count) \(noun), \(failed) failed" : "\(calls.count) \(noun)"
    }
}

private struct ToolCallRow: View {
    let call: ToolCall

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icon.frame(width: 16)
            Text(call.label)
                .font(.footnote.weight(.medium))
            Text(call.detail)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icon: some View {
        switch call.state {
        case .running: ProgressView().controlSize(.mini)
        case .done: Image(systemName: "checkmark").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark").foregroundStyle(.red)
        }
    }
}

private struct FileEditsView: View {
    let edits: [FileEdit]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(edits.enumerated()), id: \.offset) { _, edit in
                HStack(spacing: 8) {
                    Image(systemName: edit.operation == "delete" ? "trash" : "doc.text")
                        .foregroundStyle(.secondary)
                    Text(edit.path.map { URL(filePath: $0).lastPathComponent } ?? "file")
                        .font(.system(.footnote, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    if let added = edit.added { Text("+\(added)").foregroundStyle(.green) }
                    if let deleted = edit.deleted { Text("−\(deleted)").foregroundStyle(.red) }
                }
                .font(.footnote.monospacedDigit())
            }
        }
        .padding(10)
        .background(Color(.secondarySystemBackground).opacity(0.6), in: .rect(cornerRadius: 12))
    }
}
