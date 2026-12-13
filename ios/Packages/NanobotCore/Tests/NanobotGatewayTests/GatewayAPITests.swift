import Foundation
import NanobotModel
import Testing
@testable import NanobotGateway

@Suite struct GatewayAPITests {
    @Test func appendsSingleUseTokenAndClientToBootstrapSocketURL() throws {
        let data = Data(#"{"ws_url":"wss://gateway.example.ts.net/","token":"tok","api_token":"api","model_name":"m"}"#.utf8)
        let credentials = try GatewayAPI.credentials(from: data, clientId: "ios-1")
        #expect(credentials.webSocketURL.absoluteString == "wss://gateway.example.ts.net/?token=tok&client_id=ios-1")
        #expect(credentials.apiToken == "api")
        #expect(credentials.modelName == "m")
    }

    @Test func rejectsNonWebSocketBootstrapURL() {
        let data = Data(#"{"ws_url":"https://gateway.example.ts.net/","token":"tok"}"#.utf8)
        #expect(throws: GatewayError.invalidResponse("ws_url")) {
            try GatewayAPI.credentials(from: data, clientId: "ios-1")
        }
    }

    @Test func listsActiveWebSocketChatsOnly() throws {
        let data = Data("""
            {"sessions":[
              {"key":"websocket:a","title":"","preview":"hello","conversation_activity_ms":1797024104691,
               "run_started_at":null,"archived":false,"recovery_state":{"status":"awaiting_user"}},
              {"key":"websocket:b","title":"Old","archived":true},
              {"key":"telegram:42","title":"Elsewhere"},
              {"key":"websocket:c","title":"Busy","run_started_at":1797024102.8}
            ]}
            """.utf8)
        let sessions = try GatewayAPI.sessions(from: data)
        #expect(sessions.map(\.chatId) == ["a", "c"])
        #expect(sessions[0].displayTitle == "hello")
        #expect(sessions[0].needsAttention)
        #expect(sessions[0].lastActivity == Date(timeIntervalSince1970: 1797024104.691))
        #expect(sessions.map(\.isRunning) == [false, true])
    }

    @Test func decodesEventHistoryPages() throws {
        let data = Data("""
            {"schemaVersion":3,"projection":"events","page":{"has_more_before":true},"active_turn_id":"t","events":[
              {"event":"user_message","chat_id":"a","turn_id":"t","text":"hi","starts_turn":true},
              {"event":"stream_end","chat_id":"a","turn_id":"t","text":"hello"}
            ]}
            """.utf8)
        let page = try GatewayAPI.historyPage(from: data)
        #expect(page.hasMoreBefore)
        #expect(page.events.count == 2)
        #expect(Transcript(history: page.events, activeTurnId: page.activeTurnId).isWorking)
    }

    @Test func decodesTheCommandPalette() throws {
        let data = Data("""
            {"commands":[{"command":"/stop","title":"Stop task","description":"Stop the active task in this chat.",
              "icon":"square","arg_hint":"","lifecycle":"stop_active_turn","accepts_args":false},
             {"command":"/goal","title":"Goal","description":"Work toward a goal.","arg_hint":"<task>","accepts_args":true}]}
            """.utf8)
        let commands = try GatewayAPI.commands(from: data)
        #expect(commands.map(\.command) == ["/stop", "/goal"])
        #expect(commands[1].argumentHint == "<task>")
        #expect(commands[1].acceptsArguments)
    }

    @Test func treatsAChatAlreadyGoneAsDeletedButNotOneAutomationsKeep() throws {
        try LiveGateway.checkDeleted(["deleted": true])
        try LiveGateway.checkDeleted(["deleted": false])
        #expect(throws: GatewayError.self) {
            try LiveGateway.checkDeleted(["deleted": false, "blocked_by_automations": true, "automations": []])
        }
    }
}
