import Foundation

/// Compact tool summaries, ported from the TUI's `rendering/tool-renderers.ts`.
extension ToolCall {
    private static let shellTools: Set<String> = ["exec", "exec_command", "shell", "run_command"]
    private static let fileTools: Set<String> = [
        "read_file", "write_file", "edit_file", "apply_patch", "read", "write", "edit",
    ]

    public var label: String {
        if Self.shellTools.contains(name) {
            return state == .done ? "Ran" : state == .failed ? "Command failed" : "Running"
        }
        switch name {
        case "read_file", "read": return "Read"
        case "write_file", "write", "edit_file", "apply_patch", "edit": return state == .done ? "Edited" : "Editing"
        case "spawn", "spawn_agent": return state == .done ? "Delegated" : state == .failed ? "Delegation failed" : "Delegating"
        case "web_search": return "Search web"
        case "rg": return state == .done ? "Searched files" : state == .failed ? "Search failed" : "Searching files"
        case "web_fetch": return "Fetch"
        default: return name
        }
    }

    public var detail: String {
        if state == .failed, let error { return Self.compact(error) }
        let args = arguments ?? .object([:])
        if Self.shellTools.contains(name) { return Self.compact(args["command"] ?? args["cmd"] ?? result?["output"]) }
        if Self.fileTools.contains(name) { return Self.compact(args["path"] ?? args["file_path"] ?? result?["path"]) }
        switch name {
        case "spawn", "spawn_agent": return Self.compact(args["label"] ?? args["task"], limit: 56)
        case "web_search": return Self.compact(args["query"] ?? args["q"])
        case "web_fetch": return Self.compact(args["url"])
        case "rg":
            if case .array(let values) = args["args"] { return Self.compact(values.map(\.text).joined(separator: " ")) }
        default:
            break
        }
        if !args.isEmpty { return Self.compact(args) }
        return Self.compact(result)
    }

    static func compact(_ value: JSONValue?, limit: Int = 88) -> String {
        guard let value, !value.isEmpty else { return "" }
        return compact(value.text, limit: limit)
    }

    static func compact(_ text: String, limit: Int = 88) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }
}

/// Turn failure copy, matching the TUI's `platform/turn-failure.ts` English lines.
enum TurnFailureText {
    static func line(for end: TurnEnd) -> String {
        line(kind: end.failureKind, errorKind: end.failureErrorKind, attempts: end.failureAttempts)
    }

    static func line(kind: String?, errorKind: String?, attempts: Int? = nil) -> String {
        guard kind == "model" else {
            return kind == "tool"
                ? "A tool failed before the request could finish"
                : "An internal error prevented the request from finishing"
        }
        switch errorKind {
        case "empty_final_response_length": return "The model reached its output limit before returning a final answer."
        case "empty_final_response": return "The model did not return a final reply."
        case "unsupported_image":
            return "Image input is off for this preset. Check the preset or select a model that supports images."
        case "billing":
            return "Model provider quota is unavailable. Add credit or check billing for the provider account, then try again."
        default:
            let reason = switch errorKind {
            case "connection": "Could not connect to the model provider"
            case "timeout": "Model provider request timed out"
            case "rate_limit": "Model provider rate limit reached"
            case "server": "Model provider service error"
            default: "Model provider request failed"
            }
            let retries = attempts.map { $0 > 0 ? " The request still failed on attempt \($0), so retries stopped." : "" } ?? ""
            return "\(reason).\(retries) Check the provider configuration or service status, then try again."
        }
    }
}
