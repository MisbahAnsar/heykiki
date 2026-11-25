import Foundation

// Claude Code hook events, as documented at https://code.claude.com/docs/en/hooks.
// HeyKiki listens to three of them: Stop, Notification and PermissionRequest.

/// What the user (or a timeout) decided about a permission request.
public enum ClaudeDecision: String, Sendable, CaseIterable {
    case allow
    /// Allow, and ask Claude Code to save the rule it suggested (`permission_suggestions` → `updatedPermissions`).
    case always
    case deny
    /// No decision: Claude Code carries on with its own permission prompt.
    case none
}

public struct ClaudeHookEvent: Equatable, Sendable {
    public enum Kind: String, Sendable { case stop = "Stop", notification = "Notification", permissionRequest = "PermissionRequest" }

    public var kind: Kind
    public var sessionID: String
    public var cwd: String
    /// Notification only.
    public var notificationType: String
    public var message: String
    /// PermissionRequest only.
    public var toolName: String
    /// The command, file or address the tool wants to use, made safe to display.
    public var detail: String
    public var detailTruncated: Bool
    /// What "Always allow" would save, in plain words; nil when Claude Code suggested no allow rule.
    public var alwaysDescription: String?

    /// Folder name of the project the session is in.
    public var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? "project" : ClaudeText.singleLine(name, limit: 40)
    }

    /// Tools that ask the user something themselves: allowing them needs an answer, so they stay in the terminal.
    public var needsTerminalAnswer: Bool { toolName == "AskUserQuestion" || toolName == "ExitPlanMode" }

    /// nil for anything that isn't one of the three events, or isn't valid JSON.
    public static func parse(_ data: Data) -> ClaudeHookEvent? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return parse(o)
    }

    public static func parse(_ o: [String: Any]) -> ClaudeHookEvent? {
        guard let name = o["hook_event_name"] as? String, let kind = Kind(rawValue: name) else { return nil }
        let tool = o["tool_name"] as? String ?? ""
        if kind == .permissionRequest && tool.isEmpty { return nil }
        let (detail, cut) = ClaudeText.detail(tool: tool, input: o["tool_input"] as? [String: Any] ?? [:])
        let rules = ClaudeSuggestions.allowRules(o["permission_suggestions"])
        return ClaudeHookEvent(
            kind: kind,
            sessionID: o["session_id"] as? String ?? "",
            cwd: o["cwd"] as? String ?? "",
            notificationType: o["notification_type"] as? String ?? "",
            message: ClaudeText.singleLine(o["message"] as? String ?? "", limit: 140),
            toolName: ClaudeText.singleLine(tool, limit: 60),
            detail: kind == .permissionRequest ? detail : "",
            detailTruncated: kind == .permissionRequest && cut,
            alwaysDescription: ClaudeSuggestions.describe(rules))
    }

    /// Notification types that mean "Claude is waiting for you".
    public static let waitingNotificationTypes = ["permission_prompt", "idle_prompt", "agent_needs_input", "elicitation_dialog", "elicitation_url_dialog"]
}

// MARK: - Permission suggestions ("Always allow")

public enum ClaudeSuggestions {
    private static let destinations = ["session": "for this session", "localSettings": "in this project, for you",
                                       "projectSettings": "in this project's shared settings", "userSettings": "in every project"]

    /// Only suggestions that add *allow rules* are ever echoed back. A suggestion that changes the permission mode,
    /// removes rules or adds folders is deliberately ignored: one click must not widen access more than it says.
    public static func allowRules(_ raw: Any?) -> [[String: Any]] {
        (raw as? [[String: Any]] ?? []).filter { s in
            guard s["type"] as? String == "addRules", s["behavior"] as? String == "allow",
                  let d = s["destination"] as? String, destinations[d] != nil,
                  let rules = s["rules"] as? [[String: Any]], !rules.isEmpty,
                  rules.allSatisfy({ !(($0["toolName"] as? String) ?? "").isEmpty }) else { return false }
            return true
        }
    }

    public static func describe(_ suggestions: [[String: Any]]) -> String? {
        let parts = suggestions.flatMap { s -> [String] in
            let place = destinations[s["destination"] as? String ?? ""] ?? ""
            return (s["rules"] as? [[String: Any]] ?? []).map { r in
                let tool = r["toolName"] as? String ?? ""
                if let content = r["ruleContent"] as? String, !content.isEmpty { return "\(tool)(\(content)) \(place)" }
                return "every \(tool) call \(place)"
            }
        }
        guard !parts.isEmpty else { return nil }
        let first = ClaudeText.singleLine(parts[0], limit: 110)
        return parts.count == 1 ? first : "\(first), and \(parts.count - 1) more"
    }
}

// MARK: - The answer given back to Claude Code

public enum ClaudeHookOutput {
    /// The hook's stdout for a PermissionRequest, or nil to print nothing (Claude Code then asks as usual).
    /// `payload` is the original event: "always" echoes its allow-rule suggestions, exactly as received.
    public static func permission(_ decision: ClaudeDecision, payload: Data) -> Data? {
        var d: [String: Any]
        switch decision {
        case .none: return nil
        case .allow: d = ["behavior": "allow"]
        case .deny: d = ["behavior": "deny", "message": "Denied by the user in HeyKiki."]
        case .always:
            d = ["behavior": "allow"]
            let o = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]
            let rules = ClaudeSuggestions.allowRules(o?["permission_suggestions"])
            if !rules.isEmpty { d["updatedPermissions"] = rules }   // nothing suggested: a plain, one-time allow
        }
        let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]]
        return try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .withoutEscapingSlashes])
    }
}

// MARK: - Display text

public enum ClaudeText {
    /// Invisible and direction-changing characters can make a command read differently from what runs: show them.
    public static func visible(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            let v = u.value
            let hidden = (v < 32 && v != 10 && v != 9) || v == 127 || (0x80...0x9F).contains(v) || (0x200B...0x200F).contains(v)
                || (0x202A...0x202E).contains(v) || (0x2060...0x2069).contains(v) || v == 0xFEFF || v == 0x2028 || v == 0x2029
            if hidden { out += String(format: "<U+%04X>", v) } else { out.unicodeScalars.append(u) }
        }
        return out
    }

    public static func singleLine(_ s: String, limit: Int) -> String {
        let t = visible(s.split(whereSeparator: { $0.isNewline }).joined(separator: " ")).trimmingCharacters(in: .whitespaces)
        return t.count <= limit ? t : String(t.prefix(limit - 1)) + "…"
    }

    /// Long text keeps its beginning AND its end, so a command can't hide something after the cut.
    public static func middleCut(_ s: String, head: Int, tail: Int) -> (String, Bool) {
        guard s.count > head + tail else { return (s, false) }
        return (String(s.prefix(head)) + "\n[… middle not shown: check it in the terminal …]\n" + String(s.suffix(tail)), true)
    }

    public static func detail(tool: String, input: [String: Any]) -> (String, Bool) {
        let keys: [String: [String]] = ["Bash": ["command"], "PowerShell": ["command"], "Monitor": ["command"], "Read": ["file_path"], "Write": ["file_path"],
                                        "Edit": ["file_path"], "MultiEdit": ["file_path"], "NotebookEdit": ["notebook_path"], "WebFetch": ["url"],
                                        "WebSearch": ["query"], "Glob": ["pattern"], "Grep": ["pattern"]]
        var text = (keys[tool] ?? []).compactMap { input[$0] as? String }.first ?? ""
        if text.isEmpty, !input.isEmpty,
           let d = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes]) {
            text = String(decoding: d, as: UTF8.self)
        }
        let (cut, truncated) = middleCut(visible(text), head: 900, tail: 400)
        return (cut, truncated || text.contains("[… middle not shown"))
    }
}
