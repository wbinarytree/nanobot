import Foundation

/// Gateway → client events this app renders, shared by the live socket and history pages.
///
/// The gateway owns these shapes (`nanobot/webui/outbound_wire.py`); unknown events decode to
/// `.unknown` so a newer gateway can add events without breaking the client.
public enum InboundEvent: Sendable, Equatable {
    case ready(chatId: String)
    case attached(chatId: String)
    case messageAccepted(chatId: String, turnId: String)
    case userMessage(UserMessage)
    case message(AgentMessage)
    case delta(chatId: String, text: String, turnId: String?)
    case streamEnd(StreamEnd)
    case reasoningDelta(chatId: String, text: String, turnId: String?)
    case reasoningEnd(chatId: String, turnId: String?)
    case fileEdit(chatId: String, edits: [FileEdit], turnId: String?)
    case turnEnd(TurnEnd)
    case goalStatus(chatId: String, running: Bool, turnId: String?)
    case historyInvalidated(chatId: String)
    case sessionUpdated(chatId: String)
    case turnFailureNotice(TurnFailure)
    case contextCompaction(chatId: String, compactionId: String, phase: String)
    case retryStatus(chatId: String, state: String, errorKind: String)
    case recoveryState(chatId: String, status: String, recoveryId: String)
    case error(chatId: String?, detail: String?, turnId: String?)
    case unknown(String)

    public var chatId: String? {
        switch self {
        case .ready(let chatId), .attached(let chatId), .messageAccepted(let chatId, _),
             .delta(let chatId, _, _), .reasoningDelta(let chatId, _, _), .reasoningEnd(let chatId, _),
             .fileEdit(let chatId, _, _), .goalStatus(let chatId, _, _), .historyInvalidated(let chatId),
             .sessionUpdated(let chatId), .contextCompaction(let chatId, _, _),
             .retryStatus(let chatId, _, _), .recoveryState(let chatId, _, _):
            chatId
        case .userMessage(let message): message.chatId
        case .message(let message): message.chatId
        case .streamEnd(let end): end.chatId
        case .turnEnd(let end): end.chatId
        case .turnFailureNotice(let failure): failure.chatId
        case .error(let chatId, _, _): chatId
        case .unknown: nil
        }
    }

    public static func decode(_ data: Data) throws -> InboundEvent {
        try wireDecoder.decode(InboundEvent.self, from: data)
    }
}

public struct UserMessage: Sendable, Equatable, Decodable {
    public var chatId: String
    public var text: String
    public var turnId: String?
    public var startsTurn: Bool?
}

public struct AgentMessage: Sendable, Equatable, Decodable {
    public var chatId: String
    public var text: String
    /// `tool_hint` and `progress` are activity, not answer text.
    public var kind: String?
    public var toolEvents: [ToolEvent]?
    public var sideChannel: Bool?
    public var renderAs: String?
    public var turnId: String?

    public var isActivity: Bool { kind == "tool_hint" || kind == "progress" }
}

/// One phase of one tool call; `start` and `end`/`error` share a `call_id`.
public struct ToolEvent: Sendable, Equatable, Decodable {
    public var phase: String?
    public var callId: String?
    public var batchId: String?
    public var name: String?
    public var arguments: JSONValue?
    public var result: JSONValue?
    public var error: JSONValue?
    public var errorCode: String?
}

public struct StreamEnd: Sendable, Equatable, Decodable {
    public var chatId: String
    public var text: String?
    public var resuming: Bool?
    public var mergeNext: Bool?
    public var turnId: String?
}

public struct FileEdit: Sendable, Equatable, Decodable {
    public var callId: String?
    public var path: String?
    public var added: Int?
    public var deleted: Int?
    public var status: String?
    public var operation: String?
}

public struct TurnEnd: Sendable, Equatable, Decodable {
    public var chatId: String
    public var turnId: String?
    public var outcome: String?
    public var failureKind: String?
    public var failureErrorKind: String?
    public var failureAttempts: Int?
    public var latencyMs: Int?
}

public struct TurnFailure: Sendable, Equatable, Decodable {
    public var chatId: String
    public var failureKind: String
    public var failureErrorKind: String?
}

let wireDecoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
}()

extension InboundEvent: Decodable {
    private enum Head: String, CodingKey { case event }

    private struct Chat: Decodable {
        var chatId: String
        var turnId: String?
    }

    private struct Text: Decodable {
        var chatId: String
        var text: String
        var turnId: String?
    }

    private struct Edits: Decodable {
        var chatId: String
        var edits: [FileEdit]
        var turnId: String?
    }

    private struct Status: Decodable {
        var chatId: String
        var status: String
        var turnId: String?
    }

    private struct Compaction: Decodable {
        var chatId: String
        var compactionId: String
        var phase: String
    }

    private struct Retry: Decodable {
        var chatId: String
        var state: String
        var errorKind: String
    }

    private struct Recovery: Decodable {
        var chatId: String
        var status: String
        var recoveryId: String
    }

    private struct Failure: Decodable {
        var chatId: String?
        var detail: String?
        var reason: String?
        var turnId: String?
    }

    public init(from decoder: any Decoder) throws {
        let name = try decoder.container(keyedBy: Head.self).decode(String.self, forKey: .event)
        switch name {
        case "ready":
            self = .ready(chatId: try Chat(from: decoder).chatId)
        case "attached":
            self = .attached(chatId: try Chat(from: decoder).chatId)
        case "message_accepted":
            let chat = try Chat(from: decoder)
            guard let turnId = chat.turnId else {
                throw DecodingError.dataCorrupted(.init(
                    codingPath: decoder.codingPath, debugDescription: "message_accepted needs turn_id"))
            }
            self = .messageAccepted(chatId: chat.chatId, turnId: turnId)
        case "user_message":
            self = .userMessage(try UserMessage(from: decoder))
        case "message":
            self = .message(try AgentMessage(from: decoder))
        case "delta":
            let text = try Text(from: decoder)
            self = .delta(chatId: text.chatId, text: text.text, turnId: text.turnId)
        case "stream_end":
            self = .streamEnd(try StreamEnd(from: decoder))
        case "reasoning_delta":
            let text = try Text(from: decoder)
            self = .reasoningDelta(chatId: text.chatId, text: text.text, turnId: text.turnId)
        case "reasoning_end":
            let chat = try Chat(from: decoder)
            self = .reasoningEnd(chatId: chat.chatId, turnId: chat.turnId)
        case "file_edit":
            let edits = try Edits(from: decoder)
            self = .fileEdit(chatId: edits.chatId, edits: edits.edits, turnId: edits.turnId)
        case "turn_end":
            self = .turnEnd(try TurnEnd(from: decoder))
        case "goal_status":
            let status = try Status(from: decoder)
            self = .goalStatus(chatId: status.chatId, running: status.status == "running", turnId: status.turnId)
        case "history_invalidated":
            self = .historyInvalidated(chatId: try Chat(from: decoder).chatId)
        case "session_updated":
            self = .sessionUpdated(chatId: try Chat(from: decoder).chatId)
        case "turn_failure_notice":
            self = .turnFailureNotice(try TurnFailure(from: decoder))
        case "context_compaction":
            let compaction = try Compaction(from: decoder)
            self = .contextCompaction(
                chatId: compaction.chatId, compactionId: compaction.compactionId, phase: compaction.phase)
        case "retry_status":
            let retry = try Retry(from: decoder)
            self = .retryStatus(chatId: retry.chatId, state: retry.state, errorKind: retry.errorKind)
        case "recovery_state":
            let recovery = try Recovery(from: decoder)
            self = .recoveryState(chatId: recovery.chatId, status: recovery.status, recoveryId: recovery.recoveryId)
        case "error":
            let failure = try Failure(from: decoder)
            self = .error(chatId: failure.chatId, detail: failure.reason ?? failure.detail, turnId: failure.turnId)
        default:
            self = .unknown(name)
        }
    }
}
