import Foundation

/// Where the gateway lives and the WebUI password (`channels.websocket.tokenIssueSecret`).
public struct GatewayEndpoint: Sendable, Equatable {
    public var baseURL: URL
    public var secret: String
    public var clientId: String

    public init(baseURL: URL, secret: String, clientId: String) {
        self.baseURL = baseURL
        self.secret = secret
        self.clientId = clientId
    }
}

public struct GatewayCredentials: Sendable, Equatable {
    /// Carries a single-use token: bootstrap again before every connection.
    public var webSocketURL: URL
    public var apiToken: String
}

public enum GatewayError: Error, Equatable, LocalizedError {
    case unauthorized
    case http(Int)
    case invalidResponse(String)
    case notConnected

    public var errorDescription: String? {
        switch self {
        case .unauthorized: "The gateway rejected the password"
        case .http(let status): "Gateway request failed: HTTP \(status)"
        case .invalidResponse(let detail): "Gateway response is invalid: \(detail)"
        case .notConnected: "Not connected to the gateway"
        }
    }

    /// A wrong password stays wrong; everything else may succeed on retry.
    public var isRetryable: Bool {
        switch self {
        case .unauthorized, .invalidResponse: false
        case .http(let status): status == 408 || status == 429 || status >= 500
        case .notConnected: true
        }
    }
}

public struct SessionSummary: Sendable, Equatable, Identifiable {
    public var key: String
    public var chatId: String
    public var title: String
    public var preview: String
    public var lastActivity: Date?
    public var isRunning: Bool

    public var id: String { key }
    public var displayTitle: String { title.isEmpty ? preview : title }
}

public struct HistoryPage: Sendable, Equatable {
    public var events: [InboundEvent]
    public var hasMoreBefore: Bool
    /// The gateway's running turn, if any: history alone cannot say whether a turn is still live.
    public var activeTurnId: String?
}

/// REST access with the short-lived API token; a 401 re-runs bootstrap once.
public actor GatewayAPI {
    public let endpoint: GatewayEndpoint
    private let session: URLSession
    private var apiToken: String?

    public init(endpoint: GatewayEndpoint, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    public func bootstrap() async throws -> GatewayCredentials {
        var request = URLRequest(url: url("/webui/bootstrap"))
        request.setValue(endpoint.secret, forHTTPHeaderField: "X-Nanobot-Auth")
        let data = try await load(request)
        let credentials = try Self.credentials(from: data, clientId: endpoint.clientId)
        apiToken = credentials.apiToken
        return credentials
    }

    /// WebSocket chats only: other channels' sessions are not attachable from this client.
    public func sessions() async throws -> [SessionSummary] {
        try Self.sessions(from: await get("/api/sessions"))
    }

    public func history(chatId: String) async throws -> HistoryPage {
        let key = "websocket:\(chatId)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        do {
            return try Self.historyPage(
                from: await get("/api/sessions/\(key)/webui-thread?limit=120&direction=latest"))
        } catch GatewayError.http(404) {
            return HistoryPage(events: [], hasMoreBefore: false, activeTurnId: nil)
        }
    }

    private func get(_ path: String) async throws -> Data {
        if apiToken == nil { _ = try await bootstrap() }
        do {
            return try await load(authorized(path))
        } catch GatewayError.unauthorized {
            _ = try await bootstrap()
            return try await load(authorized(path))
        }
    }

    private func authorized(_ path: String) -> URLRequest {
        var request = URLRequest(url: url(path))
        request.setValue("Bearer \(apiToken ?? "")", forHTTPHeaderField: "Authorization")
        return request
    }

    private func url(_ path: String) -> URL {
        URL(string: path, relativeTo: endpoint.baseURL)?.absoluteURL ?? endpoint.baseURL
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw GatewayError.invalidResponse("not HTTP")
        }
        if status == 401 { throw GatewayError.unauthorized }
        guard (200..<300).contains(status) else { throw GatewayError.http(status) }
        return data
    }
}

extension GatewayAPI {
    static func credentials(from data: Data, clientId: String) throws -> GatewayCredentials {
        struct Payload: Decodable {
            var wsUrl: String
            var token: String?
            var apiToken: String?
        }
        let payload = try wireDecoder.decode(Payload.self, from: data)
        guard var components = URLComponents(string: payload.wsUrl),
              components.scheme == "ws" || components.scheme == "wss" else {
            throw GatewayError.invalidResponse("ws_url")
        }
        var query = components.queryItems ?? []
        if let token = payload.token, !token.isEmpty { query.append(URLQueryItem(name: "token", value: token)) }
        query.append(URLQueryItem(name: "client_id", value: clientId))
        components.queryItems = query
        guard let url = components.url else { throw GatewayError.invalidResponse("ws_url") }
        return GatewayCredentials(webSocketURL: url, apiToken: payload.apiToken ?? "")
    }

    static func sessions(from data: Data) throws -> [SessionSummary] {
        struct Payload: Decodable {
            struct Session: Decodable {
                var key: String
                var title: String?
                var preview: String?
                var conversationActivityMs: Double?
                var runStartedAt: Double?
                var archived: Bool?
            }
            var sessions: [Session]
        }
        return try wireDecoder.decode(Payload.self, from: data).sessions.compactMap { session in
            guard session.key.hasPrefix("websocket:"), session.archived != true else { return nil }
            let chatId = String(session.key.dropFirst("websocket:".count))
            guard !chatId.isEmpty else { return nil }
            return SessionSummary(
                key: session.key,
                chatId: chatId,
                title: session.title ?? "",
                preview: session.preview ?? "",
                lastActivity: session.conversationActivityMs.map { Date(timeIntervalSince1970: $0 / 1000) },
                isRunning: session.runStartedAt != nil
            )
        }
    }

    static func historyPage(from data: Data) throws -> HistoryPage {
        struct Payload: Decodable {
            struct Page: Decodable { var hasMoreBefore: Bool? }
            var schemaVersion: Int
            var projection: String?
            var events: [InboundEvent]?
            var page: Page?
            var activeTurnId: String?
        }
        let payload = try wireDecoder.decode(Payload.self, from: data)
        guard payload.projection == "events", let events = payload.events else {
            throw GatewayError.invalidResponse("history projection")
        }
        return HistoryPage(
            events: events, hasMoreBefore: payload.page?.hasMoreBefore == true, activeTurnId: payload.activeTurnId)
    }
}
