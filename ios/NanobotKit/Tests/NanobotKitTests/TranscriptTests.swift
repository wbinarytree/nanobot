import Foundation
import Testing
@testable import NanobotKit

private func events(_ json: String) throws -> [InboundEvent] {
    try wireDecoder.decode([InboundEvent].self, from: Data(json.utf8))
}

private func contents(_ transcript: Transcript) -> [TranscriptRow.Content] {
    transcript.visibleRows.map(\.content)
}

@Suite struct TranscriptTests {
    @Test func streamsAnswerAndIgnoresRepeatedFinalMessage() throws {
        var transcript = Transcript()
        transcript.appendLocalUser("hi", turnId: "t")
        for event in try events("""
            [{"event":"message_accepted","chat_id":"c","turn_id":"t"},
             {"event":"delta","chat_id":"c","turn_id":"t","text":"Hel"},
             {"event":"delta","chat_id":"c","turn_id":"t","text":"lo"},
             {"event":"stream_end","chat_id":"c","turn_id":"t"},
             {"event":"message","chat_id":"c","turn_id":"t","text":"Hello"}]
            """) {
            transcript.apply(event)
        }
        #expect(transcript.isWorking)
        #expect(contents(transcript) == [.user("hi"), .assistant("Hello")])
        transcript.apply(.turnEnd(TurnEnd(chatId: "c", turnId: "t")))
        #expect(!transcript.isWorking)
    }

    @Test func mergesToolPhasesByCallIdIntoOneActivityRow() throws {
        let transcript = Transcript(history: try events("""
            [{"event":"user_message","chat_id":"c","turn_id":"t","text":"list","starts_turn":true},
             {"event":"message","chat_id":"c","turn_id":"t","text":"","kind":"tool_hint",
              "tool_events":[{"phase":"start","call_id":"1","name":"exec","arguments":{"command":"ls"}},
                             {"phase":"start","call_id":"2","name":"read_file","arguments":{"path":"a.txt"}}]},
             {"event":"message","chat_id":"c","turn_id":"t","text":"","kind":"tool_hint",
              "tool_events":[{"phase":"end","call_id":"1","name":"exec","result":{"output":"a.txt"}},
                             {"phase":"error","call_id":"2","name":"read_file","error":"denied"}]},
             {"event":"stream_end","chat_id":"c","turn_id":"t","text":"Done"},
             {"event":"turn_end","chat_id":"c","turn_id":"t","outcome":"completed"}]
            """))
        let rows = contents(transcript)
        #expect(rows.count == 3)
        guard case .activity(let calls, _) = rows[1] else {
            Issue.record("expected activity, got \(rows[1])")
            return
        }
        #expect(calls.map(\.state) == [.done, .failed])
        #expect(calls[0].label == "Ran")
        #expect(calls[0].detail == "ls")
        #expect(calls[1].detail == "denied")
        #expect(rows[2] == .assistant("Done"))
        #expect(!transcript.isWorking)
    }

    @Test func showsModelFailureAsNotice() throws {
        let transcript = Transcript(history: try events("""
            [{"event":"user_message","chat_id":"c","turn_id":"t","text":"hi","starts_turn":true},
             {"event":"stream_end","chat_id":"c","turn_id":"t"},
             {"event":"turn_end","chat_id":"c","turn_id":"t","outcome":"failed","failure_kind":"model",
              "failure_error_kind":"rate_limit"}]
            """))
        #expect(contents(transcript) == [
            .user("hi"),
            .notice("Model provider rate limit reached. Check the provider configuration or service status, then try again."),
        ])
    }

    @Test func doesNotRepeatOwnPromptEchoedByAnotherClient() {
        var transcript = Transcript()
        transcript.appendLocalUser("hi", turnId: "t")
        transcript.apply(.userMessage(UserMessage(chatId: "c", text: "hi", turnId: "t", startsTurn: true)))
        transcript.apply(.userMessage(UserMessage(chatId: "c", text: "from laptop", turnId: "u", startsTurn: true)))
        #expect(contents(transcript) == [.user("hi"), .user("from laptop")])
    }

    @Test func keepsReasoningSeparateFromAnswer() {
        var transcript = Transcript()
        transcript.apply(.reasoningDelta(chatId: "c", text: "Let me ", turnId: "t"))
        transcript.apply(.reasoningDelta(chatId: "c", text: "check.", turnId: "t"))
        transcript.apply(.reasoningEnd(chatId: "c", turnId: "t"))
        transcript.apply(.delta(chatId: "c", text: "Answer", turnId: "t"))
        #expect(contents(transcript) == [.reasoning("Let me check."), .assistant("Answer")])
    }
}
