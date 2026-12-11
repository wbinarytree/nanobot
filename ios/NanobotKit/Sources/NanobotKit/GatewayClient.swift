import Foundation
import OSLog

public enum ConnectionStatus: Sendable, Equatable {
    case connecting
    case connected
    case reconnecting(String)
    /// Retrying cannot help, e.g. a wrong password.
    case failed(String)
}

/// One WebSocket to the gateway, multiplexing chats by `chat_id`.
///
/// Mirrors the TUI client: every connection bootstraps fresh credentials, `ready` marks the
/// connection usable, and drops reconnect with capped exponential backoff.
@MainActor
public final class GatewayClient {
    public var onEvent: ((InboundEvent) -> Void)?
    public var onStatus: ((ConnectionStatus) -> Void)?
    public private(set) var status: ConnectionStatus = .connecting

    public let api: GatewayAPI
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var generation = 0
    private var attempt = 0
    private var closedByClient = true
    private var reconnect: Task<Void, Never>?
    private let log = Logger(subsystem: "wiki.nanobot.ios", category: "gateway")

    public init(api: GatewayAPI, session: URLSession = .shared) {
        self.api = api
        self.session = session
    }

    public func connect() {
        closedByClient = false
        attempt = 0
        open()
    }

    /// Reconnect now if the socket is not usable, e.g. after returning from the background.
    public func resume() {
        guard !closedByClient, status != .connected else { return }
        reconnect?.cancel()
        reconnect = nil
        open()
    }

    public func disconnect() {
        closedByClient = true
        reconnect?.cancel()
        reconnect = nil
        generation += 1
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    public func send(_ envelope: OutboundEnvelope) async throws {
        guard let socket, status == .connected else { throw GatewayError.notConnected }
        try await socket.send(.string(String(decoding: try envelope.encoded(), as: UTF8.self)))
    }

    private func open() {
        generation += 1
        let current = generation
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        if attempt == 0 { report(.connecting) }
        Task {
            do {
                let credentials = try await api.bootstrap()
                guard current == generation, !closedByClient else { return }
                let socket = session.webSocketTask(with: credentials.webSocketURL)
                socket.maximumMessageSize = 16 << 20
                self.socket = socket
                socket.resume()
                while true {
                    let message = try await socket.receive()
                    guard current == generation else { return }
                    handle(message)
                }
            } catch {
                guard current == generation, !closedByClient else { return }
                socket = nil
                if let error = error as? GatewayError, !error.isRetryable {
                    report(.failed(error.localizedDescription))
                    return
                }
                scheduleReconnect(after: error)
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data
        switch message {
        case .string(let text): data = Data(text.utf8)
        case .data(let bytes): data = bytes
        @unknown default: return
        }
        let event: InboundEvent
        do {
            event = try InboundEvent.decode(data)
        } catch {
            // One malformed frame should not drop the conversation.
            log.error("dropped invalid gateway event: \(error.localizedDescription, privacy: .public)")
            return
        }
        if case .ready = event {
            attempt = 0
            report(.connected)
        }
        onEvent?(event)
    }

    private func scheduleReconnect(after error: any Error) {
        let delay = min(8.0, 0.5 * pow(2, Double(min(attempt, 4))))
        attempt += 1
        report(.reconnecting(Self.reason(for: error)))
        reconnect?.cancel()
        reconnect = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, !closedByClient else { return }
            reconnect = nil
            open()
        }
    }

    private func report(_ status: ConnectionStatus) {
        guard status != self.status else { return }
        self.status = status
        onStatus?(status)
    }

    /// Credential-safe reason: never echo URLs, which carry tokens.
    static func reason(for error: any Error) -> String {
        if let error = error as? GatewayError { return error.localizedDescription }
        switch (error as? URLError)?.code {
        case .cannotConnectToHost?: return "Connection refused"
        case .timedOut?: return "Connection timed out"
        case .cannotFindHost?, .dnsLookupFailed?: return "Host not found"
        case .notConnectedToInternet?, .networkConnectionLost?: return "Network unavailable"
        case .secureConnectionFailed?, .serverCertificateUntrusted?, .serverCertificateHasBadDate?:
            return "Secure connection failed"
        default: return "Connection closed"
        }
    }
}
