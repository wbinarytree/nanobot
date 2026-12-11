import Foundation

/// Client → gateway frames, matching the TUI's `OutboundEvent` subset this app sends.
public enum OutboundEnvelope: Sendable, Equatable {
    case newChat
    case attach(chatId: String)
    /// `locale` lets the gateway localize slash-command replies.
    case message(chatId: String, content: String, turnId: String, locale: String?)

    public func encoded() throws -> Data {
        var frame: [String: Any]
        switch self {
        case .newChat:
            frame = ["type": "new_chat"]
        case .attach(let chatId):
            frame = ["type": "attach", "chat_id": chatId]
        case .message(let chatId, let content, let turnId, let locale):
            frame = ["type": "message", "chat_id": chatId, "content": content, "turn_id": turnId, "webui": true]
            if let locale, content.drop(while: \.isWhitespace).hasPrefix("/") { frame["locale"] = locale }
        }
        return try JSONSerialization.data(withJSONObject: frame, options: .sortedKeys)
    }
}
