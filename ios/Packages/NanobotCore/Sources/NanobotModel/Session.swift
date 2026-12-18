import Foundation
import NanobotProtocol

public struct SessionSummary: Sendable, Equatable, Identifiable, Hashable {
    public var key: String
    public var chatId: String
    public var title: String
    public var preview: String
    /// The gateway's `updated_at`, else `created_at`: what the WebUI ages a topic by.
    public var lastActivity: Date?
    public var isRunning: Bool
    /// When the running turn started, for the list's elapsed time.
    public var runStartedAt: Date?
    /// The last turn ended waiting on the user, e.g. after a failed model request.
    public var needsAttention: Bool
    public var archived: Bool
    /// The chat's project folder; empty or the gateway's default workspace means the general project.
    public var projectPath: String
    public var projectName: String
    /// The gateway's short name for the chat, shown as `@name`.
    public var handle: String

    public init(
        key: String, chatId: String, title: String = "", preview: String = "", lastActivity: Date? = nil,
        isRunning: Bool = false, runStartedAt: Date? = nil, needsAttention: Bool = false, archived: Bool = false,
        projectPath: String = "", projectName: String = "", handle: String = ""
    ) {
        self.key = key
        self.chatId = chatId
        self.title = title
        self.preview = preview
        self.lastActivity = lastActivity
        self.isRunning = isRunning
        self.runStartedAt = runStartedAt
        self.needsAttention = needsAttention
        self.archived = archived
        self.projectPath = projectPath
        self.projectName = projectName
        self.handle = handle
    }

    public var id: String { chatId }
    public var displayTitle: String {
        let text = title.isEmpty ? preview : title
        return text.isEmpty ? "New topic" : text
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
