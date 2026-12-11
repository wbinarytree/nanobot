import Foundation
import Testing
@testable import NanobotProtocol

private func event(_ json: String) throws -> InboundEvent {
    try InboundEvent.decode(Data(json.utf8))
}

private func frame(_ envelope: OutboundEnvelope) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: envelope.encoded()) as? [String: Any] ?? [:]
}

@Suite struct InboundEventTests {
    /// The same fixtures are proved against real Python projections in
    /// `tests/webui/test_notification_contract.py` and decoded by the WebUI tests.
    @Test func decodesSharedNotificationFixtures() throws {
        var root = URL(filePath: #filePath)
        while root.lastPathComponent != "ios" { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.deletingLastPathComponent().appending(path: "packages/client-events/fixtures.json"))
        let events = try Wire.decoder.decode([InboundEvent].self, from: data)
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
        #expect(try event(#"{"event":"turn_model_updated","chat_id":"c","model_name":"anthropic/claude"}"#)
            == .turnModelUpdated(chatId: "c", modelName: "anthropic/claude"))
        let end = try event("""
            {"event":"turn_end","chat_id":"c","turn_id":"t","latency_ms":1816,"outcome":"failed",
             "failure_kind":"model","failure_error_kind":"unknown","usage":{"prompt_tokens":0}}
            """)
        #expect(end == .turnEnd(TurnEnd(
            chatId: "c", turnId: "t", outcome: "failed", failureKind: "model", failureErrorKind: "unknown",
            latencyMs: 1816)))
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
        #expect(tool.arguments?["command"] == "ls")
        #expect(tool.result?["exit_code"] == .number(0))
    }

    @Test func decodesMutationResponses() throws {
        #expect(try event(#"{"event":"webui_response","request_id":"r","ok":true,"result":{"deleted":true}}"#)
            == .response(WebUIResponse(requestId: "r", ok: true, result: ["deleted": true], error: nil)))
        let failed = try event(#"{"event":"webui_response","request_id":"r","ok":false,"error":{"status":404,"message":"gone"}}"#)
        #expect(failed == .response(WebUIResponse(requestId: "r", ok: false, result: nil, error: .init(status: 404, message: "gone"))))
    }

    @Test func toleratesEventsThisClientDoesNotRender() throws {
        #expect(try event(#"{"event":"model_request","chat_id":"c","phase":"started"}"#) == .unknown("model_request"))
    }

    @Test func rejectsKnownEventsMissingRequiredFields() {
        #expect(throws: DecodingError.self) { try event(#"{"event":"delta","chat_id":"c"}"#) }
    }

    @Test func addsLocaleOnlyToSlashCommands() throws {
        #expect(try frame(.message(chatId: "c", content: " /stop", turnId: "t", locale: "en"))["locale"] as? String == "en")
        let plain = try frame(.message(chatId: "c", content: "hello", turnId: "t", locale: "en"))
        #expect(plain["locale"] == nil)
        #expect(plain["webui"] as? Bool == true)
    }

    @Test func encodesMutationRequests() throws {
        let request = try frame(.request(requestId: "r", action: "session.delete", payload: ["key": "websocket:c"]))
        #expect(request["type"] as? String == "webui_request")
        #expect(request["action"] as? String == "session.delete")
        #expect((request["payload"] as? [String: Any])?["key"] as? String == "websocket:c")
    }
}
