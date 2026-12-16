import Foundation

// MARK: - Provider contract

public enum ProviderKind: String, Sendable, CaseIterable, Identifiable {
    /// Apple's on-device foundation model (Apple Intelligence). Default; nothing leaves the Mac.
    case appleOnDevice
    /// Ollama on this Mac (http://127.0.0.1:11434). Local.
    case ollama
    /// Any OpenAI-compatible HTTPS endpoint. Off by default; sends task context off the Mac.
    case openAICompatible

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .appleOnDevice: return "On-device (Apple Intelligence)"
        case .ollama: return "Ollama (local)"
        case .openAICompatible: return "OpenAI-compatible API"
        }
    }
    public var isLocal: Bool { self != .openAICompatible }
}

public enum ProviderAvailability: Equatable, Sendable {
    case available
    case unavailable(String)
    public var isAvailable: Bool { self == .available }
    public var reason: String? { if case .unavailable(let r) = self { return r } else { return nil } }
}

public enum ProviderError: Error, Equatable, Sendable, CustomStringConvertible {
    case unavailable(String)
    case http(Int, String)
    case badResponse(String)
    case notConfigured(String)
    case contextTooLong

    public var description: String {
        switch self {
        case .unavailable(let r): return r
        case .http(let code, let body): return "Provider returned HTTP \(code). \(Redactor.redact(String(body.prefix(160))))"
        case .badResponse(let r): return "Unexpected provider response: \(r)"
        case .notConfigured(let r): return r
        case .contextTooLong: return "That's more context than the model can take. Try a smaller folder or shorter text."
        }
    }
    /// Network blips / busy model can be retried.
    public var isRecoverable: Bool {
        switch self {
        case .http(let c, _): return c == 429 || c >= 500
        case .badResponse, .unavailable: return true
        default: return false
        }
    }
}

/// A text-in/text-out model. Implementations must honour Swift task cancellation.
public protocol LLMProvider: Sendable {
    var kind: ProviderKind { get }
    var displayName: String { get }
    /// Host the data goes to ("this Mac" for local providers); shown before anything is sent.
    var destination: String { get }
    func availability() async -> ProviderAvailability
    func complete(instructions: String, prompt: String) async throws -> String
}

// MARK: - Prompts

public enum Prompts {
    public static let reply = """
    \(KikiPersona.voiceStyle) Write a short message for the user to send, in the user's own voice (first person). If a message to \
    reply to is given, reply to it and match its tone, and write it in English only; otherwise write the message from what the user wants it to say. \
    Never use Hindi or any other language. \
    Keep every time, day, date, name and number exactly as the user said it ("3 p.m." stays "3 p.m."). Do not add facts, plans or \
    questions the user did not ask for. Output ONLY the message text: no preamble, no quotes, no subject line.
    """

    public static let transform = """
    \(KikiPersona.voiceStyle) You edit and write text exactly as the user asks, for a busy developer. Apply the instruction to the given text. \
    Output ONLY the resulting text: no preamble, no explanation, no surrounding quotes. Keep names, numbers, URLs, file paths and code \
    identifiers unchanged unless asked to change them, and keep code as code. Always write in English. If asked to translate into Hindi or any other language, \
    keep the result in English and do not output that language. For a commit \
    message use conventional-commit style: an imperative subject of at most 72 characters, then an optional short body.
    """

    public static let planner = """
    You are Kiki, the careful macOS assistant inside the HeyKiki app. Pick exactly ONE action for the user's request from this list:
    \(ActionKind.catalog)
    Reply with JSON only: {"action": "<action id>", "summary": "<one short sentence describing what you will do>"}
    Rules: use explain_clipboard only if the user mentions copied text or the clipboard. Never invent file paths.
    """

    public static let explain = """
    \(KikiPersona.voiceStyle) Explain the given text clearly for a developer in at most 6 short sentences or bullets. \
    If it is code, say what it does and point out anything risky. Do not repeat the text.
    """

    public static let summarize = """
    \(KikiPersona.voiceStyle) Summarize this project folder for a developer: what it is, the tech stack, how it is organised \
    (main folders and what they contain) and where to start reading. Use at most 8 short bullet points. Only use the facts given.
    """

    public static let diagnose = """
    You are Kiki, an expert debugging assistant. Given an error message (and optionally a project outline), reply with JSON only:
    {"diagnosis": "<the likely cause in 1-3 sentences>", "fix": "<concrete fix steps, short>", \
    "draft_path": "<optional relative path for a NEW markdown note, e.g. KIKI_FIX.md, or empty>", \
    "draft": "<optional markdown content for that note, or empty>"}
    Never suggest deleting files or running destructive commands.
    """

    public static func plannerPrompt(_ c: ActionContext) -> String {
        var p = "User request: \(c.utterance)"
        if let app = c.activeApp { p += "\nFront app: \(app)" }
        p += "\nHas selected text: \(c.selectedText?.isEmpty == false ? "yes" : "unknown")"
        p += "\nProject folder chosen: \(c.projectRoot != nil ? "yes" : "no")"
        return p
    }
}

public struct DiagnosisReply: Equatable, Sendable {
    public var diagnosis: String
    public var fix: String
    public var draftPath: String?
    public var draft: String?

    public init(diagnosis: String, fix: String, draftPath: String? = nil, draft: String? = nil) {
        self.diagnosis = diagnosis; self.fix = fix; self.draftPath = draftPath; self.draft = draft
    }

    public static func parse(_ text: String) -> DiagnosisReply {
        guard let o = JSONExtract.object(in: text) else {
            return DiagnosisReply(diagnosis: text.trimmingCharacters(in: .whitespacesAndNewlines), fix: "", draftPath: nil, draft: nil)
        }
        func str(_ k: String) -> String? {
            guard let v = (o[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
            return v
        }
        return DiagnosisReply(diagnosis: str("diagnosis") ?? "", fix: str("fix") ?? "", draftPath: str("draft_path"), draft: str("draft"))
    }

    /// The draft note Kiki offers to write (always a new markdown file the user reviews first).
    public func draftNote(errorText: String) -> String {
        if let draft, !draft.isEmpty { return draft.hasSuffix("\n") ? draft : draft + "\n" }
        return """
        # Kiki: proposed fix

        ## Error
        ```
        \(String(errorText.prefix(2_000)))
        ```

        ## Likely cause
        \(diagnosis)

        ## Fix
        \(fix)

        """
    }
}

// MARK: - OpenAI-compatible wire format (pure, testable)

public enum OpenAIWire {
    public static func chatURL(base: URL) -> URL {
        let s = base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if s.hasSuffix("/chat/completions") { return URL(string: s)! }
        return URL(string: s + "/chat/completions") ?? base
    }

    public static func body(model: String, instructions: String, prompt: String) -> Data {
        let o: [String: Any] = ["model": model, "temperature": 0.2, "stream": false,
                                "messages": [["role": "system", "content": instructions], ["role": "user", "content": prompt]]]
        return (try? JSONSerialization.data(withJSONObject: o)) ?? Data()
    }

    public static func content(from data: Data) throws -> String {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ProviderError.badResponse("not JSON") }
        if let choices = o["choices"] as? [[String: Any]], let m = choices.first?["message"] as? [String: Any],
           let c = m["content"] as? String { return c }
        // Ollama /api/chat shape.
        if let m = o["message"] as? [String: Any], let c = m["content"] as? String { return c }
        throw ProviderError.badResponse("no message content")
    }

    /// One OpenAI `data: {...}` SSE line → the delta text (empty for keep-alives, tool calls and `[DONE]`).
    public static func sseDelta(_ line: String) -> String {
        if case .text(let s) = sseEvent(line) { return s }
        return ""
    }

    /// One OpenAI SSE line, including streamed tool-call fragments, or one of the two about a web look-up
    /// (website/lib/chat-lookup.ts): that she is looking, and the pages once the answer is there.
    public static func sseEvent(_ line: String) -> ChatSSEPiece {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("data:") else { return .none }
        let payload = t.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty { return .none }
        if payload == "[DONE]" { return .done }
        guard let data = payload.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .none }
        if o["object"] as? String == "kiki.lookup" {
            if o["state"] as? String == "searching" { return .lookingUp }
            let pages = (o["sources"] as? [[String: Any]] ?? []).compactMap { WebSource(title: $0["title"] as? String, url: $0["url"] as? String) }
            return pages.isEmpty ? .none : .sources(Array(pages.prefix(WebSource.limit)))
        }
        guard let choices = o["choices"] as? [[String: Any]],
              let choice = choices.first else { return .none }
        let delta = choice["delta"] as? [String: Any] ?? [:]
        if let calls = delta["tool_calls"] as? [[String: Any]], let tc = calls.first {
            let index = tc["index"] as? Int ?? 0
            let id = tc["id"] as? String
            let fn = tc["function"] as? [String: Any]
            return .toolFragment(index: index, id: id, name: fn?["name"] as? String,
                                 arguments: fn?["arguments"] as? String ?? "")
        }
        if let c = delta["content"] as? String, !c.isEmpty { return .text(c) }
        if let fr = choice["finish_reason"] as? String, !fr.isEmpty { return .finish(fr) }
        return .none
    }

}

public enum ChatSSEPiece: Equatable, Sendable {
    case none
    case text(String)
    case toolFragment(index: Int, id: String?, name: String?, arguments: String)
    case lookingUp
    case sources([WebSource])
    case finish(String?)
    case done
}

extension OpenAIWire {
    /// Only https, or http to this Mac, are accepted as endpoints.
    public static func isAllowedEndpoint(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return false }
        if scheme == "https" { return true }
        return scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1")
    }
}
