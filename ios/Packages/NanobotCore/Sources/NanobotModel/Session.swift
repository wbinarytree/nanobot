import Foundation
import NanobotProtocol

public struct SessionSummary: Sendable, Equatable, Identifiable, Hashable {
    public var key: String
    public var chatId: String
    public var title: String
    public var preview: String
    public var lastActivity: Date?
    public var isRunning: Bool
    /// The last turn ended waiting on the user, e.g. after a failed model request.
    public var needsAttention: Bool

    public init(
        key: String, chatId: String, title: String = "", preview: String = "", lastActivity: Date? = nil,
        isRunning: Bool = false, needsAttention: Bool = false
    ) {
        self.key = key
        self.chatId = chatId
        self.title = title
        self.preview = preview
        self.lastActivity = lastActivity
        self.isRunning = isRunning
        self.needsAttention = needsAttention
    }

    public var id: String { chatId }
    public var displayTitle: String {
        let text = title.isEmpty ? preview : title
        return text.isEmpty ? "New chat" : text
    }
}

public struct HistoryPage: Sendable, Equatable {
    public var events: [InboundEvent]
    public var hasMoreBefore: Bool
    /// The gateway's running turn, if any: history alone cannot say whether a turn is still live.
    public var activeTurnId: String?

    public init(events: [InboundEvent], hasMoreBefore: Bool = false, activeTurnId: String? = nil) {
        self.events = events
        self.hasMoreBefore = hasMoreBefore
        self.activeTurnId = activeTurnId
    }
}

/// A gateway slash command, as `/api/commands` publishes it.
public struct SlashCommand: Sendable, Equatable, Identifiable, Hashable {
    public var command: String
    public var title: String
    public var description: String
    public var argumentHint: String
    public var acceptsArguments: Bool

    public init(command: String, title: String, description: String, argumentHint: String = "", acceptsArguments: Bool = false) {
        self.command = command
        self.title = title
        self.description = description
        self.argumentHint = argumentHint
        self.acceptsArguments = acceptsArguments
    }

    public var id: String { command }

    /// Commands matching a draft that is still only `/prefix`.
    public static func suggestions(for draft: String, in commands: [SlashCommand]) -> [SlashCommand] {
        guard draft.hasPrefix("/"), !draft.contains(where: \.isWhitespace) else { return [] }
        let prefix = draft.lowercased()
        return commands.filter { $0.command.lowercased().hasPrefix(prefix) && $0.command.lowercased() != prefix }
    }
}

/// Chat-list sections by recency, with running chats first.
public enum SessionSection: Sendable, Hashable, CaseIterable {
    case running, today, yesterday, week, older

    public var title: String {
        switch self {
        case .running: "Running"
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .week: "Previous 7 days"
        case .older: "Older"
        }
    }

    public static func group(
        _ sessions: [SessionSummary], now: Date = .now, calendar: Calendar = .current
    ) -> [(section: SessionSection, sessions: [SessionSummary])] {
        let sorted = sessions.sorted { ($0.lastActivity ?? .distantPast) > ($1.lastActivity ?? .distantPast) }
        let grouped = Dictionary(grouping: sorted) { section(for: $0, now: now, calendar: calendar) }
        return allCases.compactMap { section in grouped[section].map { (section, $0) } }
    }

    static func section(for session: SessionSummary, now: Date, calendar: Calendar) -> SessionSection {
        if session.isRunning { return .running }
        guard let date = session.lastActivity else { return .older }
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        if let week = calendar.date(byAdding: .day, value: -7, to: now), date >= week { return .week }
        return .older
    }
}
