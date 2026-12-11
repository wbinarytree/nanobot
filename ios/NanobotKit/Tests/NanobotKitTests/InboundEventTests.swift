import Foundation
import Testing
@testable import NanobotKit

private func event(_ json: String) throws -> InboundEvent {
    try InboundEvent.decode(Data(json.utf8))
}

@Suite struct InboundEventTests {
    /// The same fixtures are proved against real Python projections in
    /// `tests/webui/test_notification_contract.py` and decoded by the WebUI tests.
    @Test func decodesSharedNotificationFixtures() throws {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "packages/client-events/fixtures.json"))
        let events = try wireDecoder.decode([InboundEvent].self, from: data)
        #expect(!events.isEmpty)
        for decoded in events {
            switch decoded {
            case .contextCompaction(let chatId, _, _), .recoveryState(let chatId, _, _), .retryStatus(let chatId, _, _):
                #expect(chatId == "chat")
            default:
                Issue.record("unexpected decoding \(decoded)")
            }
        }
    }

    @Test func decodesTurnLifecycle() throws {
        #expect(try event(#"{"event":"message_accepted","chat_id":"c","turn_id":"t","starts_turn":true}"#)
            == .messageAccepted(chatId: "c", turnId: "t"))
        #expect(try event(#"{"event":"goal_status","chat_id":"c","status":"running","turn_id":"t"}"#)
            == .goalStatus(chatId: "c", running: true, turnId: "t"))
        let end = try event("""
            {"event":"turn_end","chat_id":"c","turn_id":"t","latency_ms":1816,"outcome":"failed",
             "failure_kind":"model","failure_error_kind":"unknown","usage":{"prompt_tokens":0}}
            """)
        #expect(end == .turnEnd(TurnEnd(
            chatId: "c", turnId: "t", outcome: "failed", failureKind: "model",
            failureErrorKind: "unknown", failureAttempts: nil, latencyMs: 1816)))
    }

    @Test func decodesToolEventsFromProgressMessages() throws {
        let decoded = try event("""
            {"event":"message","chat_id":"c","text":"exec(\\"ls\\")","kind":"tool_hint","turn_id":"t",
             "tool_events":[{"version":1,"phase":"end","call_id":"call-1","batch_id":"i1:b0","name":"exec",
             "arguments":{"command":"ls","timeout":30},"result":{"output":"a\\nb","exit_code":0},
             "error":null,"files":[],"embeds":[]}]}
            """)
        guard case .message(let message) = decoded, let tool = message.toolEvents?.first else {
            Issue.record("expected a tool message")
            return
        }
        #expect(message.isActivity)
        #expect(tool.callId == "call-1")
        #expect(tool.batchId == "i1:b0")
        #expect(tool.arguments?["command"] == .string("ls"))
        #expect(tool.result?["exit_code"] == .number(0))
    }

    @Test func toleratesEventsThisClientDoesNotRender() throws {
        #expect(try event(#"{"event":"model_request","chat_id":"c","phase":"started"}"#) == .unknown("model_request"))
    }

    @Test func rejectsKnownEventsMissingRequiredFields() {
        #expect(throws: DecodingError.self) { try event(#"{"event":"delta","chat_id":"c"}"#) }
    }

    @Test func addsLocaleOnlyToSlashCommands() throws {
        func frame(_ content: String) throws -> [String: Any] {
            let data = try OutboundEnvelope.message(chatId: "c", content: content, turnId: "t", locale: "en").encoded()
            return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        }
        #expect(try frame(" /stop")["locale"] as? String == "en")
        #expect(try frame("hello")["locale"] == nil)
        #expect(try frame("hello")["webui"] as? Bool == true)
    }
}
