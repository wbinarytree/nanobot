import Foundation
import NanobotDesign
import NanobotModel
import NanobotProtocol
import Observation

/// One chat on this device: its transcript, draft, and the turn in progress.
@MainActor @Observable
public final class ChatStore {
    public enum Phase: Equatable {
        case loading
        case ready
        case failed(String)
    }

    public let chatId: String
    public private(set) var transcript = Transcript()
    public private(set) var phase: Phase = .loading
    public private(set) var modelName: String?
    public private(set) var workingSince: Date?
    /// Bumps on every transcript change, so the view can follow the newest output.
    public private(set) var revision = 0
    /// Haptic triggers.
    public private(set) var sentCount = 0
    public private(set) var finishedCount = 0
    public var draft = ""
    public var commands: [SlashCommand]

    @ObservationIgnored private let gateway: any GatewayService
    @ObservationIgnored private let report: @MainActor (ToastMessage) -> Void
    @ObservationIgnored private let onSend: @MainActor (String) -> Void
    /// Live events that arrive while history loads, applied on top of it.
    @ObservationIgnored private var pending: [InboundEvent]?
    /// Bumped by every load; only the newest may install its page.
    @ObservationIgnored private var loads = 0
    @ObservationIgnored private var hasOpened = false

    init(
        chatId: String, gateway: any GatewayService, commands: [SlashCommand],
        report: @escaping @MainActor (ToastMessage) -> Void, onSend: @escaping @MainActor (String) -> Void
    ) {
        self.chatId = chatId
        self.gateway = gateway
        self.commands = commands
        self.report = report
        self.onSend = onSend
    }

    public var suggestions: [SlashCommand] { SlashCommand.suggestions(for: draft, in: commands) }

    public var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Opening twice is harmless: views call this from `.task`.
    public func open() async {
        guard !hasOpened else { return }
        hasOpened = true
        await load()
    }

    public func reload() async { await load() }

    /// Start buffering now, so nothing between the reason to reload and the load itself is lost.
    private func reloadSoon() {
        if pending == nil { pending = [] }
        Task { await load() }
    }

    public func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let turnId = UUID().uuidString.lowercased()
        // Commands answer as the gateway; only prompts appear as the user's bubble.
        let isCommand = text.hasPrefix("/")
        if !isCommand { change { $0.appendLocalUser(text, turnId: turnId) } }
        draft = ""
        sentCount += 1
        onSend(text)
        Task {
            do {
                try await gateway.send(text, chatId: chatId, turnId: turnId)
            } catch {
                if !isCommand { change { $0.discardLocalUser(turnId: turnId) } }
                if draft.isEmpty { draft = text }
                report(ToastMessage("Not sent. \(error.localizedDescription)"))
            }
        }
    }

    public func stop() {
        Task {
            do {
                try await gateway.send("/stop", chatId: chatId, turnId: UUID().uuidString.lowercased())
            } catch {
                report(ToastMessage("Couldn't stop. \(error.localizedDescription)"))
            }
        }
    }

    func handle(_ event: InboundEvent) {
        switch event {
        case .turnModelUpdated(_, let name):
            modelName = name
        case .historyInvalidated:
            reloadSoon()
            return
        default:
            break
        }
        if pending != nil {
            pending?.append(event)
            return
        }
        // The socket can repeat what the page already showed.
        guard !transcript.represents(event) else { return }
        let missedBefore = transcript.missedText
        change { $0.apply(event) }
        if case .turnEnd = event { finishedCount += 1 }
        if transcript.missedText, !missedBefore { reloadSoon() }
    }

    func reconnected() {
        guard hasOpened else { return }
        reloadSoon()
    }

    private func load() async {
        loads += 1
        let load = loads
        // An unfinished earlier load's buffer carries on: this page is newer, and repeats are skipped.
        if pending == nil { pending = [] }
        if gateway.status == .connected {
            // Read history only once the socket is subscribed, so the page and the socket overlap
            // rather than leave a gap; `represents` drops the overlap.
            try? await gateway.attach(chatId: chatId)
        }
        do {
            let page = try await gateway.history(chatId: chatId)
            guard load == loads else { return }
            var loaded = Transcript(history: page.events, activeTurnId: page.activeTurnId)
            // Chunks already shown are older than anything buffered, and no page holds them.
            for event in transcript.openChunks + (pending ?? []) where !loaded.represents(event) { loaded.apply(event) }
            pending = nil
            change { $0 = loaded }
            phase = .ready
            // A stream that ended while this page loaded can still lack its start; the next page has it.
            if loaded.missedText { reloadSoon() }
        } catch {
            guard load == loads else { return }
            let missed = pending ?? []
            pending = nil
            change { transcript in
                for event in missed where !transcript.represents(event) { transcript.apply(event) }
            }
            if transcript.rows.isEmpty {
                phase = .failed(error.localizedDescription)
            } else {
                report(ToastMessage("Couldn't refresh this chat. \(error.localizedDescription)"))
            }
        }
    }

    private func change(_ update: (inout Transcript) -> Void) {
        update(&transcript)
        revision += 1
        if transcript.isWorking, workingSince == nil {
            workingSince = .now
        } else if !transcript.isWorking {
            workingSince = nil
        }
    }
}
