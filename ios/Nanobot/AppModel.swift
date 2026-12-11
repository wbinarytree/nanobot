import Foundation
import NanobotKit
import Observation
import SwiftUI

/// Owns the saved gateway, the one socket, and routing of events to open chats.
@MainActor @Observable
final class AppModel {
    enum SignInError: LocalizedError {
        case invalidURL

        var errorDescription: String? { "Enter the gateway address, e.g. https://my-mac.tailnet.ts.net" }
    }

    private(set) var isSignedIn = false
    private(set) var serverURL: URL?
    private(set) var status: ConnectionStatus = .connecting
    private(set) var sessions: [SessionSummary] = []
    private(set) var sessionsError: String?
    var path: [String] = []

    @ObservationIgnored private var client: GatewayClient?
    @ObservationIgnored private var openChats: [String: ChatModel] = [:]
    /// Chats we asked to attach; any other `attached` answers a pending `new_chat`.
    @ObservationIgnored private var pendingAttach: Set<String> = []
    @ObservationIgnored private var pendingNewChat: CheckedContinuation<String, any Error>?
    @ObservationIgnored private var sessionRefresh: Task<Void, Never>?

    private static let serverKey = "gatewayURL"
    private static let clientKey = "clientId"

    init() {
        #if DEBUG
        // Simulator and UI-test runs sign in without the form; nothing is saved.
        let environment = ProcessInfo.processInfo.environment
        if let server = environment["NANOBOT_GATEWAY_URL"], let password = environment["NANOBOT_GATEWAY_PASSWORD"],
           let url = Self.gatewayURL(from: server) {
            start(url: url, secret: password)
            return
        }
        #endif
        if let saved = UserDefaults.standard.string(forKey: Self.serverKey), let url = URL(string: saved),
           let secret = Keychain.password(for: saved) {
            start(url: url, secret: secret)
        }
    }

    var savedServer: String { UserDefaults.standard.string(forKey: Self.serverKey) ?? "" }

    /// Bootstrap once before saving, so a wrong address or password never gets stored.
    func signIn(server: String, password: String) async throws {
        guard let url = Self.gatewayURL(from: server) else { throw SignInError.invalidURL }
        _ = try await GatewayAPI(endpoint: endpoint(url, password)).bootstrap()
        UserDefaults.standard.set(url.absoluteString, forKey: Self.serverKey)
        Keychain.setPassword(password, for: url.absoluteString)
        start(url: url, secret: password)
    }

    func signOut() {
        if let serverURL { Keychain.deletePassword(for: serverURL.absoluteString) }
        client?.disconnect()
        client = nil
        openChats = [:]
        sessions = []
        path = []
        isSignedIn = false
    }

    func sceneBecameActive() {
        client?.resume()
        scheduleSessionRefresh(after: .zero)
    }

    func refreshSessions() async {
        guard let client else { return }
        do {
            sessions = try await client.api.sessions()
            sessionsError = nil
        } catch {
            sessionsError = error.localizedDescription
        }
    }

    func chat(_ chatId: String) -> ChatModel {
        if let chat = openChats[chatId] { return chat }
        let chat = ChatModel(chatId: chatId, app: self)
        openChats[chatId] = chat
        return chat
    }

    func closeChat(_ chatId: String) {
        openChats[chatId] = nil
    }

    func newChat() async throws -> String {
        guard pendingNewChat == nil else { throw GatewayError.notConnected }
        // Wait before sending: `attached` can be handled before `send` returns.
        return try await withCheckedThrowingContinuation { continuation in
            pendingNewChat = continuation
            Task {
                do {
                    try await send(.newChat)
                } catch {
                    guard let pending = pendingNewChat else { return }
                    pendingNewChat = nil
                    pending.resume(throwing: error)
                }
            }
        }
    }

    func attach(_ chatId: String) async throws {
        pendingAttach.insert(chatId)
        try await send(.attach(chatId: chatId))
    }

    func send(_ envelope: OutboundEnvelope) async throws {
        guard let client else { throw GatewayError.notConnected }
        try await client.send(envelope)
    }

    func history(_ chatId: String) async throws -> HistoryPage {
        guard let client else { throw GatewayError.notConnected }
        return try await client.api.history(chatId: chatId)
    }

    private func start(url: URL, secret: String) {
        client?.disconnect()
        let client = GatewayClient(api: GatewayAPI(endpoint: endpoint(url, secret)))
        client.onStatus = { [weak self] status in self?.statusChanged(status) }
        client.onEvent = { [weak self] event in self?.handle(event) }
        self.client = client
        serverURL = url
        isSignedIn = true
        client.connect()
    }

    private func statusChanged(_ status: ConnectionStatus) {
        self.status = status
        guard status != .connected, let pending = pendingNewChat else { return }
        pendingNewChat = nil
        pending.resume(throwing: GatewayError.notConnected)
    }

    private func handle(_ event: InboundEvent) {
        switch event {
        case .ready:
            // A new socket has no attachments: re-attach open chats and catch up on missed events.
            pendingAttach = []
            for chat in openChats.values { Task { await chat.open() } }
            scheduleSessionRefresh(after: .zero)
        case .attached(let chatId):
            if pendingAttach.remove(chatId) == nil, let pending = pendingNewChat {
                pendingNewChat = nil
                pending.resume(returning: chatId)
            }
        case .messageAccepted, .turnEnd, .sessionUpdated:
            scheduleSessionRefresh(after: .milliseconds(400))
        default:
            break
        }
        if let chatId = event.chatId { openChats[chatId]?.apply(event) }
    }

    private func scheduleSessionRefresh(after delay: Duration) {
        sessionRefresh?.cancel()
        sessionRefresh = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await refreshSessions()
        }
    }

    private func endpoint(_ url: URL, _ secret: String) -> GatewayEndpoint {
        let defaults = UserDefaults.standard
        let clientId = defaults.string(forKey: Self.clientKey) ?? {
            let id = "ios-\(UUID().uuidString.prefix(8).lowercased())"
            defaults.set(id, forKey: Self.clientKey)
            return id
        }()
        return GatewayEndpoint(baseURL: url, secret: secret, clientId: clientId)
    }

    /// Accepts `host`, `host:port` or a full URL; a bare host gets HTTPS (Tailscale Serve).
    static func gatewayURL(from input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let text = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var components = URLComponents(string: text), let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https", components.host?.isEmpty == false else { return nil }
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
