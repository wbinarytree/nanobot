import Foundation
import NanobotModel
import NanobotProtocol
import Testing
@testable import NanobotFeatures

@MainActor
final class FakeGateway: GatewayService {
    let host = "gateway.test"
    var status: ConnectionStatus = .connected
    var defaultModelName: String? = "test/model"
    var listed: [SessionSummary] = []
    var history: [String: HistoryPage] = [:]
    var sendError: GatewayError?
    var deleteError: GatewayError?
    /// Deletes wait for `releaseDelete()`, to look at the list while the gateway works.
    var holdsDeletes = false
    private var heldDelete: CheckedContinuation<Void, Never>?
    private(set) var sent: [(text: String, chatId: String)] = []
    private(set) var attached: [String] = []
    private(set) var deleted: [String] = []
    private var subscribers: [AsyncStream<InboundEvent>.Continuation] = []

    func connect() {}
    func suspend() {}
    func resume() {}
    func disconnect() {}
    func statusUpdates() -> AsyncStream<ConnectionStatus> { AsyncStream { $0.yield(status) } }

    func events() -> AsyncStream<InboundEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: InboundEvent.self)
        subscribers.append(continuation)
        return stream
    }

    func emit(_ event: InboundEvent) {
        for subscriber in subscribers { subscriber.yield(event) }
    }

    func sessions() async throws -> [SessionSummary] { listed }
    func history(chatId: String) async throws -> HistoryPage { history[chatId] ?? HistoryPage(events: []) }
    func commands() async throws -> [SlashCommand] { [SlashCommand(command: "/stop", title: "Stop", description: "")] }
    func newChat() async throws -> String { "fresh" }
    func attach(chatId: String) async throws { attached.append(chatId) }

    func send(_ text: String, chatId: String, turnId: String) async throws {
        if let sendError { throw sendError }
        sent.append((text, chatId))
    }

    func deleteChat(_ session: SessionSummary) async throws {
        if holdsDeletes { await withCheckedContinuation { heldDelete = $0 } }
        if let deleteError { throw deleteError }
        deleted.append(session.chatId)
    }

    func releaseDelete() {
        heldDelete?.resume()
        heldDelete = nil
    }
}

/// Lets queued main-actor tasks and stream deliveries run.
@MainActor
private func settle() async {
    for _ in 0..<20 { await Task.yield() }
}

@MainActor
@Suite struct ChatStoreTests {
    @Test func loadsHistoryAndAttachesForLiveEvents() async {
        let gateway = FakeGateway()
        gateway.history["c"] = HistoryPage(events: [
            .userMessage(UserMessage(chatId: "c", text: "hi", turnId: "t")),
            .message(AgentMessage(chatId: "c", text: "hello", turnId: "t")),
        ])
        let workspace = Workspace(gateway: gateway)
        let chat = workspace.chat(for: "c")
        await chat.open()
        #expect(gateway.attached == ["c"])
        #expect(chat.phase == .ready)
        #expect(chat.transcript.visibleRows.map(\.content) == [.user("hi"), .assistant("hello")])

        gateway.emit(.delta(chatId: "c", text: "more", turnId: "u"))
        gateway.emit(.delta(chatId: "other", text: "not here", turnId: "v"))
        await settle()
        #expect(chat.transcript.visibleRows.last?.content == .assistant("more"))
        #expect(chat.workingSince != nil)
    }

    @Test func showsPromptAtOnceAndRestoresItWhenSendingFails() async {
        let gateway = FakeGateway()
        let workspace = Workspace(gateway: gateway)
        let chat = workspace.chat(for: "c")
        await chat.open()

        chat.draft = "  run the tests "
        chat.send()
        #expect(chat.draft.isEmpty)
        #expect(chat.transcript.visibleRows.map(\.content) == [.user("run the tests")])
        await settle()
        #expect(gateway.sent.map(\.text) == ["run the tests"])

        gateway.sendError = .notConnected
        chat.draft = "again"
        chat.send()
        await settle()
        #expect(chat.draft == "again")
        #expect(chat.transcript.visibleRows.map(\.content) == [.user("run the tests")])
        #expect(workspace.toast?.isError == true)
    }

    @Test func stopsWithTheGatewayCommandWithoutABubble() async {
        let gateway = FakeGateway()
        let workspace = Workspace(gateway: gateway)
        let chat = workspace.chat(for: "c")
        await chat.open()
        chat.stop()
        chat.draft = "/status"
        chat.send()
        await settle()
        #expect(gateway.sent.map(\.text) == ["/stop", "/status"])
        #expect(chat.transcript.rows.isEmpty)
    }

    @Test func suggestsGatewayCommandsWhileTypingOne() async {
        let gateway = FakeGateway()
        let workspace = Workspace(gateway: gateway)
        await settle()
        let chat = workspace.chat(for: "c")
        chat.draft = "/st"
        #expect(chat.suggestions.map(\.command) == ["/stop"])
    }
}

@MainActor
@Suite struct WorkspaceTests {
    @Test func newChatIsListedAndSelectedBeforeItsFirstMessage() async {
        let gateway = FakeGateway()
        let workspace = Workspace(gateway: gateway)
        await workspace.newChat()
        #expect(workspace.selection == "fresh")
        #expect(workspace.sessions.session(for: "fresh")?.displayTitle == "New chat")

        await workspace.sessions.load()
        #expect(workspace.sessions.session(for: "fresh") != nil, "kept until the gateway lists it")
    }

    @Test func turnsMarkChatsRunningInTheList() async {
        let gateway = FakeGateway()
        gateway.listed = [SessionSummary(key: "websocket:c", chatId: "c", title: "Chat")]
        let workspace = Workspace(gateway: gateway)
        await workspace.sessions.load()
        gateway.emit(.messageAccepted(chatId: "c", turnId: "t"))
        await settle()
        #expect(workspace.sessions.session(for: "c")?.isRunning == true)
        #expect(workspace.sessions.sections.map(\.section) == [.running])
        gateway.emit(.turnEnd(TurnEnd(chatId: "c", turnId: "t")))
        await settle()
        #expect(workspace.sessions.session(for: "c")?.isRunning == false)
    }

    @Test func deletingTheOpenChatClearsTheSelection() async {
        let gateway = FakeGateway()
        let session = SessionSummary(key: "websocket:c", chatId: "c", title: "Chat")
        gateway.listed = [session]
        let workspace = Workspace(gateway: gateway)
        await workspace.sessions.load()
        workspace.selection = "c"
        await workspace.delete(session)
        #expect(gateway.deleted == ["c"])
        #expect(workspace.selection == nil)
        #expect(workspace.sessions.sessions.isEmpty)
    }

    @Test func deletingLeavesTheListAtOnceAndReturnsIfTheGatewayRefuses() async {
        let gateway = FakeGateway()
        let session = SessionSummary(key: "websocket:c", chatId: "c", title: "Chat")
        gateway.listed = [session]
        gateway.holdsDeletes = true
        gateway.deleteError = .rejected("Not allowed")
        let workspace = Workspace(gateway: gateway)
        await workspace.sessions.load()

        let deletion = Task { await workspace.delete(session) }
        await settle()
        #expect(workspace.sessions.sessions.isEmpty, "no bounce while the gateway works")
        await workspace.sessions.load()
        #expect(workspace.sessions.sessions.isEmpty, "a listing taken meanwhile does not restore it")

        gateway.releaseDelete()
        await deletion.value
        #expect(workspace.sessions.session(for: "c") != nil)
        #expect(workspace.toast != nil)
    }
}

@MainActor
@Suite struct AppStoreTests {
    @Test func savesCredentialsOnlyAfterTheGatewayAcceptsThem() async {
        let credentials = InMemoryCredentialStore()
        let rejecting = AppEnvironment(
            credentials: credentials, verify: { _ in throw GatewayError.unauthorized }, makeGateway: { _ in FakeGateway() })
        let app = AppStore(environment: rejecting)
        await app.signIn(address: "my-mac.tail.ts.net", password: "wrong")
        #expect(app.workspace == nil)
        #expect(credentials.load() == nil)
        #expect(app.signInError?.contains("password") == true)

        let accepting = AppEnvironment(credentials: credentials, verify: { _ in }, makeGateway: { _ in FakeGateway() })
        let signedIn = AppStore(environment: accepting)
        await signedIn.signIn(address: "my-mac.tail.ts.net", password: "right")
        #expect(signedIn.workspace != nil)
        #expect(credentials.load()?.baseURL.absoluteString == "https://my-mac.tail.ts.net")
        #expect(signedIn.lastAddress == "my-mac.tail.ts.net")

        signedIn.signOut()
        #expect(signedIn.workspace == nil)
        #expect(credentials.load() == nil)
    }

    @Test func rejectsAnAddressItCannotUse() async {
        let app = AppStore(environment: .demo)
        await app.signIn(address: "ftp://nope", password: "x")
        #expect(app.signInError?.hasPrefix("Enter the gateway address") == true)
    }
}
