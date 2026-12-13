import Foundation
import NanobotModel
import NanobotProtocol

/// The production `GatewayService`: REST through `GatewayAPI`, everything live through one socket.
///
/// Owns the wire-level bookkeeping features should not see: which `attached` answers which
/// request, and which `webui_response` settles which mutation.
@MainActor
public final class LiveGateway: GatewayService {
    public let host: String
    public private(set) var status: ConnectionStatus = .connecting
    public private(set) var defaultModelName: String?

    private let api: GatewayAPI
    private let socket: GatewaySocket
    private let statuses = Broadcast<ConnectionStatus>(buffering: .bufferingNewest(1))
    private let inbound = Broadcast<InboundEvent>(buffering: .unbounded)
    /// Chats we asked to attach; any other `attached` answers the pending `new_chat`.
    private var pendingAttach: Set<String> = []
    private var pendingNewChat: (id: UUID, continuation: CheckedContinuation<String, any Error>)?
    private var pendingRequests: [String: CheckedContinuation<JSONValue?, any Error>] = [:]

    public init(endpoint: GatewayEndpoint, session: URLSession = .shared) {
        host = endpoint.baseURL.host() ?? endpoint.baseURL.absoluteString
        api = GatewayAPI(endpoint: endpoint, session: session)
        socket = GatewaySocket(api: api, session: session)
        socket.onStatus = { [weak self] in self?.statusChanged($0) }
        socket.onEvent = { [weak self] in self?.handle($0) }
        socket.onCredentials = { [weak self] in self?.defaultModelName = $0.modelName ?? self?.defaultModelName }
    }

    /// Sign-in check: bootstrap once without opening a socket, so a wrong password is never saved.
    nonisolated public static func verify(_ endpoint: GatewayEndpoint, session: URLSession = .shared) async throws {
        _ = try await GatewayAPI(endpoint: endpoint, session: session).bootstrap()
    }

    public func connect() { socket.connect() }
    public func suspend() { socket.suspend() }
    public func resume() { socket.resume() }

    public func disconnect() {
        socket.disconnect()
        failPending(GatewayError.notConnected)
    }

    public func statusUpdates() -> AsyncStream<ConnectionStatus> { statuses.subscribe(initial: status) }
    public func events() -> AsyncStream<InboundEvent> { inbound.subscribe() }

    public func sessions() async throws -> [SessionSummary] { try await api.sessions() }
    public func history(chatId: String) async throws -> HistoryPage { try await api.history(chatId: chatId) }
    public func commands() async throws -> [SlashCommand] { try await api.commands() }

    public func newChat() async throws -> String {
        guard pendingNewChat == nil else { throw GatewayError.rejected("A new chat is already being created") }
        // Wait before sending: `attached` can be handled before `send` returns.
        let id = UUID()
        return try await withCheckedThrowingContinuation { continuation in
            pendingNewChat = (id, continuation)
            Task {
                do {
                    try await socket.send(.newChat)
                } catch {
                    settleNewChat(.failure(error), only: id)
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(15))
                settleNewChat(.failure(GatewayError.timedOut), only: id)
            }
        }
    }

    public func attach(chatId: String) async throws {
        pendingAttach.insert(chatId)
        try await socket.send(.attach(chatId: chatId))
    }

    public func send(_ text: String, chatId: String, turnId: String) async throws {
        let locale = Locale.preferredLanguages.first ?? "en"
        try await socket.send(.message(chatId: chatId, content: text, turnId: turnId, locale: locale))
    }

    public func deleteChat(_ session: SessionSummary) async throws {
        _ = try await request("session.delete", payload: ["key": .string(session.key)])
    }

    private func request(_ action: String, payload: [String: JSONValue]) async throws -> JSONValue? {
        let requestId = "ios-\(UUID().uuidString.lowercased())"
        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[requestId] = continuation
            Task {
                do {
                    try await socket.send(.request(requestId: requestId, action: action, payload: payload))
                } catch {
                    settleRequest(requestId, .failure(error))
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(20))
                settleRequest(requestId, .failure(GatewayError.timedOut))
            }
        }
    }

    private func handle(_ event: InboundEvent) {
        switch event {
        case .ready:
            pendingAttach = []
        case .attached(let chatId):
            if pendingAttach.remove(chatId) == nil { settleNewChat(.success(chatId)) }
        case .response(let response):
            if response.ok {
                settleRequest(response.requestId, .success(response.result))
            } else {
                settleRequest(response.requestId, .failure(GatewayError.rejected(response.error?.message ?? "Request failed")))
            }
        case .runtimeModelUpdated(let modelName):
            defaultModelName = modelName
        default:
            break
        }
        inbound.yield(event)
    }

    private func statusChanged(_ status: ConnectionStatus) {
        self.status = status
        if status != .connected { failPending(GatewayError.notConnected) }
        statuses.yield(status)
    }

    /// `only` limits a timeout or send failure to the request that scheduled it.
    private func settleNewChat(_ result: Result<String, any Error>, only id: UUID? = nil) {
        guard let pending = pendingNewChat, id == nil || pending.id == id else { return }
        pendingNewChat = nil
        pending.continuation.resume(with: result)
    }

    private func settleRequest(_ requestId: String, _ result: Result<JSONValue?, any Error>) {
        pendingRequests.removeValue(forKey: requestId)?.resume(with: result)
    }

    private func failPending(_ error: GatewayError) {
        settleNewChat(.failure(error))
        for requestId in pendingRequests.keys { settleRequest(requestId, .failure(error)) }
    }
}

/// Multicast for `AsyncStream`: every subscriber gets every element from subscription on.
@MainActor
final class Broadcast<Element: Sendable> {
    private var continuations: [UUID: AsyncStream<Element>.Continuation] = [:]
    private let buffering: AsyncStream<Element>.Continuation.BufferingPolicy

    init(buffering: AsyncStream<Element>.Continuation.BufferingPolicy) {
        self.buffering = buffering
    }

    func subscribe(initial: Element? = nil) -> AsyncStream<Element> {
        let (stream, continuation) = AsyncStream.makeStream(of: Element.self, bufferingPolicy: buffering)
        let id = UUID()
        continuations[id] = continuation
        if let initial { continuation.yield(initial) }
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.continuations[id] = nil }
        }
        return stream
    }

    func yield(_ element: Element) {
        for continuation in continuations.values { continuation.yield(element) }
    }
}
