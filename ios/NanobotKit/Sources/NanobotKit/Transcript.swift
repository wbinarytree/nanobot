import Foundation

public struct ToolCall: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable { case running, done, failed }

    public var id: String
    public var name: String
    public var arguments: JSONValue?
    public var result: JSONValue?
    public var error: String?
    public var state: State
    public var batchId: String?
}

public struct TranscriptRow: Sendable, Equatable, Identifiable {
    public enum Content: Sendable, Equatable {
        case user(String)
        case assistant(String)
        case reasoning(String)
        /// One uninterrupted run of tool calls and progress lines.
        case activity(calls: [ToolCall], notes: [String])
        case fileEdits([FileEdit])
        case notice(String)
    }

    public let id: Int
    public var content: Content
    public var turnId: String?
}

/// Projects gateway events onto display rows, for history pages and the live stream alike.
///
/// This follows the TUI transcript (`tui/src/client/api.ts` `fetchHistory` and `app/app.ts`);
/// the gateway remains the owner of what happened, this only decides how it is grouped.
public struct Transcript: Sendable, Equatable {
    public private(set) var rows: [TranscriptRow] = []
    public private(set) var isWorking = false

    private var nextId = 0
    private var stream: (row: Int, turnId: String?)?
    private var lastAnswer: (row: Int, turnId: String?)?
    private var reasoningRow: Int?

    public init() {}

    public init(history: [InboundEvent], activeTurnId: String? = nil) {
        for event in history { apply(event) }
        isWorking = activeTurnId != nil
    }

    public static func == (lhs: Transcript, rhs: Transcript) -> Bool {
        lhs.rows == rhs.rows && lhs.isWorking == rhs.isWorking
    }

    /// Rows worth drawing: an assistant row stays hidden until it has text.
    public var visibleRows: [TranscriptRow] {
        rows.filter { row in
            if case .assistant(let text) = row.content { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } else { true }
        }
    }

    /// Show a sent prompt immediately; the gateway confirms it with `message_accepted`.
    public mutating func appendLocalUser(_ text: String, turnId: String) {
        closeTurnSegments()
        append(.user(text), turnId: turnId)
    }

    /// Withdraw a prompt the socket never accepted, so it can return to the composer.
    public mutating func discardLocalUser(turnId: String) {
        rows.removeAll { $0.turnId == turnId && $0.isUser }
        // Row positions may have shifted; the next event starts fresh segments.
        closeTurnSegments()
        lastAnswer = nil
    }

    public mutating func apply(_ event: InboundEvent) {
        switch event {
        case .messageAccepted:
            isWorking = true
        case .userMessage(let message):
            guard !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if let turnId = message.turnId, rows.contains(where: { $0.turnId == turnId && $0.isUser }) { return }
            closeTurnSegments()
            append(.user(message.text), turnId: message.turnId)
        case .goalStatus(_, let running, _):
            isWorking = running
        case .delta(_, let text, let turnId):
            isWorking = true
            reasoningRow = nil
            appendAnswer(text, turnId: turnId)
        case .streamEnd(let end):
            if stream == nil, let text = end.text, !text.isEmpty { appendAnswer("", turnId: end.turnId) }
            if let current = stream, let text = end.text { rows[current.row].content = .assistant(text) }
            if let current = stream { lastAnswer = current }
            if end.resuming != true || end.mergeNext != true { stream = nil }
        case .reasoningDelta(_, let text, let turnId):
            isWorking = true
            if let row = reasoningRow, case .reasoning(let previous) = rows[row].content {
                rows[row].content = .reasoning(previous + text)
            } else {
                reasoningRow = append(.reasoning(text), turnId: turnId)
            }
        case .reasoningEnd:
            reasoningRow = nil
        case .message(let message):
            applyMessage(message)
        case .fileEdit(_, let edits, let turnId):
            guard !edits.isEmpty else { return }
            if let last = rows.indices.last, case .fileEdits(let previous) = rows[last].content {
                rows[last].content = .fileEdits(Self.merge(previous, edits))
            } else {
                append(.fileEdits(edits), turnId: turnId)
            }
        case .turnEnd(let end):
            if end.outcome == "failed" { append(.notice(TurnFailureText.line(for: end)), turnId: end.turnId) }
            closeTurnSegments()
            lastAnswer = nil
            isWorking = false
        case .turnFailureNotice(let failure):
            append(.notice(TurnFailureText.line(kind: failure.failureKind, errorKind: failure.failureErrorKind)),
                   turnId: nil)
        case .error(_, let detail, let turnId):
            append(.notice(detail ?? "The gateway rejected the request"), turnId: turnId)
        case .ready, .attached, .historyInvalidated, .sessionUpdated, .contextCompaction, .retryStatus,
             .recoveryState, .unknown:
            break
        }
    }

    private mutating func applyMessage(_ message: AgentMessage) {
        if message.kind == "reasoning" { return }
        if message.isActivity {
            isWorking = true
            appendActivity(message)
            return
        }
        if message.sideChannel == true || message.renderAs == "text" {
            append(.assistant(message.text), turnId: message.turnId)
            return
        }
        // A final message can repeat the answer already delivered by the stream.
        if let current = stream, current.turnId == message.turnId {
            rows[current.row].content = .assistant(message.text)
            lastAnswer = current
        } else if let answer = lastAnswer, answer.turnId == message.turnId,
                  rows[answer.row].content == .assistant(message.text) {
            return
        } else {
            let row = append(.assistant(message.text), turnId: message.turnId)
            lastAnswer = (row, message.turnId)
        }
        stream = nil
    }

    private mutating func appendAnswer(_ text: String, turnId: String?) {
        if let current = stream, current.turnId == turnId, case .assistant(let previous) = rows[current.row].content {
            rows[current.row].content = .assistant(previous + text)
        } else {
            stream = (append(.assistant(text), turnId: turnId), turnId)
        }
    }

    private mutating func appendActivity(_ message: AgentMessage) {
        let row: Int
        if let last = rows.indices.last, case .activity = rows[last].content, stream == nil {
            row = last
        } else {
            row = append(.activity(calls: [], notes: []), turnId: message.turnId)
        }
        guard case .activity(var calls, var notes) = rows[row].content else { return }
        let events = message.toolEvents ?? []
        if events.isEmpty {
            let note = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty, notes.last != note { notes.append(note) }
        }
        for event in events {
            let id = event.callId.flatMap { $0.isEmpty ? nil : $0 } ?? "\(row)-\(calls.count)"
            let call = ToolCall(
                id: id,
                name: event.name ?? "tool",
                arguments: event.arguments,
                result: event.result,
                error: event.error.flatMap { $0.isEmpty ? nil : $0.text },
                state: event.phase == "error" ? .failed : event.phase == "end" ? .done : .running,
                batchId: event.batchId
            )
            if let index = calls.firstIndex(where: { $0.id == id }) {
                let previous = calls[index]
                calls[index] = call
                calls[index].arguments = call.arguments ?? previous.arguments
                calls[index].result = call.result ?? previous.result
            } else {
                calls.append(call)
            }
        }
        rows[row].content = .activity(calls: calls, notes: notes)
    }

    private mutating func closeTurnSegments() {
        stream = nil
        reasoningRow = nil
    }

    @discardableResult
    private mutating func append(_ content: TranscriptRow.Content, turnId: String?) -> Int {
        rows.append(TranscriptRow(id: nextId, content: content, turnId: turnId))
        nextId += 1
        return rows.count - 1
    }

    private static func merge(_ previous: [FileEdit], _ next: [FileEdit]) -> [FileEdit] {
        var merged = previous
        for edit in next {
            if let index = merged.firstIndex(where: { $0.path == edit.path && $0.callId == edit.callId }) {
                merged[index] = edit
            } else {
                merged.append(edit)
            }
        }
        return merged
    }
}

extension TranscriptRow {
    var isUser: Bool {
        if case .user = content { true } else { false }
    }
}
