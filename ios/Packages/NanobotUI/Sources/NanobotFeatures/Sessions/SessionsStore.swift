import Foundation
import NanobotModel
import NanobotProtocol
import Observation

/// The chat list: the gateway's sessions, kept fresh by live events between reloads.
@MainActor @Observable
public final class SessionsStore {
    public enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    public private(set) var sessions: [SessionSummary] = []
    public private(set) var phase: Phase = .loading
    public var query = ""

    @ObservationIgnored private let gateway: any GatewayService
    /// Chats created here that the gateway does not list until their first message.
    @ObservationIgnored private var created: [String: SessionSummary] = [:]
    /// Removed from the list already; a listing taken before the gateway finishes must not restore them.
    @ObservationIgnored private var deleting: Set<String> = []
    @ObservationIgnored private var refresh: Task<Void, Never>?

    init(gateway: any GatewayService) {
        self.gateway = gateway
    }

    public var sections: [(section: SessionSection, sessions: [SessionSummary])] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = needle.isEmpty ? sessions : sessions.filter {
            $0.title.localizedStandardContains(needle) || $0.preview.localizedStandardContains(needle)
        }
        return SessionSection.group(matches)
    }

    public func session(for chatId: String) -> SessionSummary? {
        sessions.first { $0.chatId == chatId }
    }

    public func load() async {
        do {
            let listed = try await gateway.sessions()
            let known = Set(listed.map(\.chatId))
            created = created.filter { !known.contains($0.key) }
            sessions = (listed + created.values).filter { !deleting.contains($0.chatId) }
            phase = .loaded
        } catch {
            if sessions.isEmpty { phase = .failed(error.localizedDescription) }
        }
    }

    /// Leaves the list at once, as the swipe that asked for it already shows; returns if the gateway refuses.
    func delete(_ session: SessionSummary) async throws {
        let chatId = session.chatId
        sessions.removeAll { $0.chatId == chatId }
        // The gateway does not know a chat until its first message.
        guard created.removeValue(forKey: chatId) == nil else { return }
        deleting.insert(chatId)
        defer { deleting.remove(chatId) }
        do {
            try await gateway.deleteChat(session)
        } catch {
            if self.session(for: chatId) == nil { sessions.append(session) }
            throw error
        }
    }

    func insertNew(chatId: String) {
        let session = SessionSummary(key: "websocket:\(chatId)", chatId: chatId, lastActivity: .now)
        created[chatId] = session
        sessions.append(session)
    }

    /// Show a sent prompt in the list before the gateway's next listing confirms it.
    func noteSent(chatId: String, text: String) {
        update(chatId) { session in
            if session.title.isEmpty && session.preview.isEmpty { session.preview = text }
            session.lastActivity = .now
            session.isRunning = true
        }
    }

    func handle(_ event: InboundEvent) {
        switch event {
        case .messageAccepted(let chatId, _):
            update(chatId) { $0.isRunning = true }
        case .goalStatus(let chatId, let running, _):
            update(chatId) { $0.isRunning = running }
            scheduleRefresh()
        case .turnEnd(let end):
            update(end.chatId) { $0.isRunning = false }
            scheduleRefresh()
        case .sessionUpdated, .userMessage:
            scheduleRefresh()
        default:
            break
        }
    }

    private func update(_ chatId: String, _ change: (inout SessionSummary) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.chatId == chatId }) else { return }
        change(&sessions[index])
        if created[chatId] != nil { created[chatId] = sessions[index] }
    }

    /// Bursts of events coalesce into one listing.
    private func scheduleRefresh() {
        refresh?.cancel()
        refresh = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await load()
        }
    }
}
