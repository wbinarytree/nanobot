import Foundation
import NanobotKit
import Observation

/// One open chat: history from REST, then live events from the shared socket.
@MainActor @Observable
final class ChatModel {
    let chatId: String
    private(set) var transcript = Transcript()
    private(set) var isLoading = false
    private(set) var error: String?
    var draft = ""

    @ObservationIgnored private weak var app: AppModel?
    /// Live events that arrive while history loads are replayed on top of it.
    @ObservationIgnored private var buffered: [InboundEvent]?

    init(chatId: String, app: AppModel) {
        self.chatId = chatId
        self.app = app
    }

    var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Attach first so nothing is missed, then load history underneath the buffered live events.
    func open() async {
        guard let app else { return }
        buffered = buffered ?? []
        isLoading = transcript.rows.isEmpty
        defer {
            buffered = nil
            isLoading = false
        }
        do {
            try await app.attach(chatId)
            let page = try await app.history(chatId)
            var next = Transcript(history: page.events, activeTurnId: page.activeTurnId)
            for event in buffered ?? [] { next.apply(event) }
            transcript = next
            error = nil
        } catch {
            for event in buffered ?? [] { transcript.apply(event) }
            self.error = error.localizedDescription
        }
    }

    func apply(_ event: InboundEvent) {
        if case .historyInvalidated = event {
            Task { await open() }
            return
        }
        if buffered != nil {
            buffered?.append(event)
        } else {
            transcript.apply(event)
        }
    }

    func submit() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let app else { return }
        let turnId = UUID().uuidString.lowercased()
        draft = ""
        // Show the prompt before sending: the reply can be handled before `send` returns.
        transcript.appendLocalUser(text, turnId: turnId)
        do {
            try await app.send(.message(chatId: chatId, content: text, turnId: turnId, locale: Self.locale))
            error = nil
        } catch {
            transcript.discardLocalUser(turnId: turnId)
            draft = text
            self.error = error.localizedDescription
        }
    }

    /// The gateway's `/stop` command cancels the running turn, as in the WebUI.
    func stop() async {
        guard let app else { return }
        let turnId = UUID().uuidString.lowercased()
        do {
            try await app.send(.message(chatId: chatId, content: "/stop", turnId: turnId, locale: Self.locale))
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static var locale: String { Locale.preferredLanguages.first ?? "en" }
}
