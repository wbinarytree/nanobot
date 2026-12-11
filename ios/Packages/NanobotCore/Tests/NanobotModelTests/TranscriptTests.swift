import Foundation
import NanobotProtocol
import Testing
@testable import NanobotModel

private func events(_ json: String) throws -> [InboundEvent] {
    try Wire.decoder.decode([InboundEvent].self, from: Data(json.utf8))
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
             {"event":"delta","chat_id":"c","turn_id":"t","text":"lo"}]
            """) {
            transcript.apply(event)
        }
        #expect(transcript.isStreamingAnswer)
        transcript.apply(.streamEnd(StreamEnd(chatId: "c", turnId: "t")))
        transcript.apply(.message(AgentMessage(chatId: "c", text: "Hello", turnId: "t")))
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
        #expect(calls[0].output == "a.txt")
        #expect(calls[1].detail == "denied")
        #expect(rows[2] == .assistant("Done"))
        #expect(!transcript.isWorking)
    }

    @Test func settlesCallsStillRunningWhenTheTurnEnds() {
        var transcript = Transcript()
        transcript.apply(.message(AgentMessage(
            chatId: "c", text: "", kind: "tool_hint",
            toolEvents: [ToolEvent(phase: "start", callId: "1", name: "exec")], turnId: "t")))
        #expect(transcript.liveToolCall?.id == "1")
        transcript.apply(.turnEnd(TurnEnd(chatId: "c", turnId: "t", outcome: "cancelled")))
        guard case .activity(let calls, _) = transcript.rows[0].content else {
            Issue.record("expected activity")
            return
        }
        #expect(calls.map(\.state) == [.failed])
        #expect(transcript.liveToolCall == nil)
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
            .notice(
                "Model provider rate limit reached. Check the provider configuration or service status, then try again.",
                isFailure: true),
        ])
    }

    @Test func doesNotRepeatOwnPromptEchoedByAnotherClient() {
        var transcript = Transcript()
        transcript.appendLocalUser("hi", turnId: "t")
        transcript.apply(.userMessage(UserMessage(chatId: "c", text: "hi", turnId: "t", startsTurn: true)))
        transcript.apply(.userMessage(UserMessage(chatId: "c", text: "from laptop", turnId: "u", startsTurn: true)))
        #expect(contents(transcript) == [.user("hi"), .user("from laptop")])
        transcript.discardLocalUser(turnId: "t")
        #expect(contents(transcript) == [.user("from laptop")])
    }

    @Test func closesReasoningWhenTheAnswerStarts() {
        var transcript = Transcript()
        transcript.apply(.reasoningDelta(chatId: "c", text: "Let me ", turnId: "t"))
        transcript.apply(.reasoningDelta(chatId: "c", text: "check.", turnId: "t"))
        #expect(contents(transcript) == [.reasoning("Let me check.", isStreaming: true)])
        transcript.apply(.delta(chatId: "c", text: "Answer", turnId: "t"))
        #expect(contents(transcript) == [.reasoning("Let me check.", isStreaming: false), .assistant("Answer")])
    }
}

@Suite struct ActivityGraphTests {
    private func calls(_ batches: [String?]) -> [ToolCall] {
        batches.enumerated().map { ToolCall(id: "\($0.offset)", name: "exec", state: .done, batchId: $0.element) }
    }

    @Test func keepsSequentialCallsOnTheTrunk() {
        let graph = ActivityGraph(calls: calls([nil, "i1:b0", nil]))
        #expect(graph.laneCount == 1)
        #expect(graph.segments.map(\.lane) == [0, 0, 0])
    }

    @Test func fansParallelBatchOutAndJoinsAfterIt() {
        let graph = ActivityGraph(calls: calls([nil, "i1:b0", "i1:b0", "i1:b0", nil]))
        #expect(graph.laneCount == 3)
        #expect(graph.segments.map(\.lane) == [0, 0, 1, 2, 0])
        #expect(graph.segments[1].forks == [1, 2])
        #expect(graph.segments[2].passes == [1, 2])
        #expect(graph.segments[3].joins == [1, 2])
        #expect(graph.segments[4] == .init(lane: 0))
    }

    @Test func summarizesWhatARunDid() {
        let run = [
            ToolCall(id: "1", name: "exec", state: .done),
            ToolCall(id: "2", name: "read_file", state: .done),
            ToolCall(id: "3", name: "exec", state: .done),
            ToolCall(id: "4", name: "edit_file", state: .done),
        ]
        #expect(ToolCall.summary(of: run) == "Ran 2 commands, read a file, and edited a file")
        #expect(ToolCall.summary(of: [ToolCall(id: "1", name: "list_mcp_tools", state: .done)]) == "Used a tool")
    }

    @Test func sharesTheLastLaneBeyondTheCap() {
        let graph = ActivityGraph(calls: calls(Array(repeating: "b", count: 6)))
        #expect(graph.segments.map(\.lane) == [0, 1, 2, 3, 3, 3])
        #expect(graph.laneCount == ActivityGraph.maxSideLanes + 1)
    }
}

@Suite struct SessionTests {
    @Test func groupsByRecencyWithRunningChatsFirst() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let day: TimeInterval = 86_400
        let sessions = [
            SessionSummary(key: "a", chatId: "a", lastActivity: now - 30 * day),
            SessionSummary(key: "b", chatId: "b", lastActivity: now - 60),
            SessionSummary(key: "c", chatId: "c", lastActivity: now - 3 * day),
            SessionSummary(key: "d", chatId: "d", lastActivity: now - 2 * day, isRunning: true),
        ]
        let groups = SessionSection.group(sessions, now: now, calendar: calendar)
        #expect(groups.map(\.section) == [.running, .today, .week, .older])
        #expect(groups.map { $0.sessions.map(\.chatId) } == [["d"], ["b"], ["c"], ["a"]])
    }

    @Test func suggestsCommandsOnlyWhileTypingOne() {
        let commands = [
            SlashCommand(command: "/stop", title: "Stop task", description: ""),
            SlashCommand(command: "/status", title: "Status", description: ""),
            SlashCommand(command: "/new", title: "New chat", description: ""),
        ]
        #expect(SlashCommand.suggestions(for: "/st", in: commands).map(\.command) == ["/stop", "/status"])
        #expect(SlashCommand.suggestions(for: "/stop now", in: commands).isEmpty)
        #expect(SlashCommand.suggestions(for: "hello", in: commands).isEmpty)
    }

    @Test func normalizesGatewayAddresses() {
        #expect(GatewayEndpoint.baseURL(from: " my-mac.tail.ts.net ")?.absoluteString == "https://my-mac.tail.ts.net")
        #expect(GatewayEndpoint.baseURL(from: "HTTP://127.0.0.1:8765/chat?x=1")?.absoluteString == "http://127.0.0.1:8765")
        #expect(GatewayEndpoint.baseURL(from: "ftp://host") == nil)
        #expect(GatewayEndpoint.baseURL(from: "") == nil)
    }
}
