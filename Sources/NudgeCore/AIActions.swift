import Foundation

// MARK: - Permission model
//
// Every action Kiki can take declares a permission level up front. The model only *proposes*
// actions; `ActionValidator` decides what is allowed, and the app enforces approval for writes.

public enum PermissionLevel: String, Sendable, CaseIterable {
    /// Reads context the user pointed at (selection, chosen folder, pasted text). No side effects.
    case readContext
    /// Writes one file inside the user-selected project, only after the user approves a diff.
    case writeFileWithApproval
    /// Deleting, moving or overwriting without review. Never allowed.
    case destructiveForbidden
    /// Running shell commands. Disabled in this build.
    case shell

    public var isAllowed: Bool { self == .readContext || self == .writeFileWithApproval }
    public var requiresApproval: Bool { self == .writeFileWithApproval }
}

public enum ActionKind: String, Sendable, CaseIterable {
    case explainSelection = "explain_selection"
    case explainClipboard = "explain_clipboard"
    case summarizeFolder = "summarize_folder"
    case diagnoseError = "diagnose_error"
    case writeDraftFile = "write_draft_file"
    case deleteFile = "delete_file"
    case runShell = "run_shell"

    public var permission: PermissionLevel {
        switch self {
        case .explainSelection, .explainClipboard, .summarizeFolder, .diagnoseError: return .readContext
        case .writeDraftFile: return .writeFileWithApproval
        case .deleteFile: return .destructiveForbidden
        case .runShell: return .shell
        }
    }

    public var title: String {
        switch self {
        case .explainSelection: return "Explain selected text"
        case .explainClipboard: return "Explain what you copied"
        case .summarizeFolder: return "Summarize project folder"
        case .diagnoseError: return "Diagnose error"
        case .writeDraftFile: return "Write draft file"
        case .deleteFile: return "Delete file"
        case .runShell: return "Run shell command"
        }
    }

    /// One-line description given to the model. Forbidden actions are still listed so the model
    /// can name them, but the validator always rejects them.
    public var modelDescription: String {
        switch self {
        case .explainSelection: return "explain the text the user has selected in the front app"
        case .explainClipboard: return "explain the clipboard text (ONLY if the user explicitly mentions copied text or the clipboard)"
        case .summarizeFolder: return "summarize the structure of a project folder the user picks"
        case .diagnoseError: return "diagnose a developer error message and propose a fix"
        case .writeDraftFile: return "write a draft file into the selected project (needs user approval)"
        case .deleteFile: return "delete a file (forbidden)"
        case .runShell: return "run a terminal command (disabled)"
        }
    }

    /// Actions offered to the model (all of them; validation enforces permissions).
    public static var catalog: String {
        allCases.map { "- \($0.rawValue): \($0.modelDescription)" }.joined(separator: "\n")
    }
}

// MARK: - Proposals

/// What the model (or the keyword router) suggests doing. Untrusted until validated.
public struct ActionProposal: Equatable, Sendable {
    public var action: String
    public var summary: String
    public var arguments: [String: String]
    public var source: String

    public init(action: String, summary: String = "", arguments: [String: String] = [:], source: String = "model") {
        self.action = action; self.summary = summary; self.arguments = arguments; self.source = source
    }

    /// Parses the first JSON object in a model reply (tolerates ```json fences and chatter around it).
    public static func parse(_ text: String) -> ActionProposal? {
        guard let obj = JSONExtract.object(in: text) else { return nil }
        guard let action = (obj["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !action.isEmpty else { return nil }
        var args: [String: String] = [:]
        if let a = obj["arguments"] as? [String: Any] {
            for (k, v) in a { if let s = v as? String { args[k] = s } else if let n = v as? NSNumber { args[k] = n.stringValue } }
        }
        return ActionProposal(action: action.lowercased(), summary: (obj["summary"] as? String) ?? "", arguments: args)
    }
}

public enum JSONExtract {
    /// Finds the first balanced `{...}` in `text` that parses as a JSON object.
    public static func object(in text: String) -> [String: Any]? {
        let chars = Array(text.unicodeScalars)
        var i = 0
        while i < chars.count {
            if chars[i] == "{" {
                var depth = 0, inString = false, escaped = false
                var j = i
                while j < chars.count {
                    let c = chars[j]
                    if inString {
                        if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
                    } else if c == "\"" { inString = true }
                    else if c == "{" { depth += 1 }
                    else if c == "}" {
                        depth -= 1
                        if depth == 0 {
                            var s = String.UnicodeScalarView(); s.append(contentsOf: chars[i...j])
                            if let d = String(s).data(using: .utf8),
                               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return o }
                            break
                        }
                    }
                    j += 1
                }
            }
            i += 1
        }
        return nil
    }
}

// MARK: - Context & validation

/// Everything the validator may use. Captured by the app; nothing here is sent anywhere by itself.
public struct ActionContext: Equatable, Sendable {
    public var utterance: String
    public var activeApp: String?
    public var selectedText: String?
    /// Only filled when the user explicitly asked about copied text / the clipboard.
    public var clipboardText: String?
    public var projectRoot: URL?
    /// Extra text the user pasted into Kiki's text box (e.g. an error log).
    public var pastedText: String?

    public init(utterance: String, activeApp: String? = nil, selectedText: String? = nil,
                clipboardText: String? = nil, projectRoot: URL? = nil, pastedText: String? = nil) {
        self.utterance = utterance; self.activeApp = activeApp; self.selectedText = selectedText
        self.clipboardText = clipboardText; self.projectRoot = projectRoot; self.pastedText = pastedText
    }

    /// The user must say "copied"/"clipboard"/"pasteboard" for Kiki to read the clipboard.
    public static func mentionsClipboard(_ utterance: String) -> Bool {
        let u = utterance.lowercased()
        return ["copied", "clipboard", "pasteboard", "what i copy"].contains { u.contains($0) }
    }

    public var clipboardConsent: Bool { Self.mentionsClipboard(utterance) }
}

public struct ValidatedAction: Equatable, Sendable {
    public var kind: ActionKind
    public var summary: String
    /// Text the action works on (selection, clipboard or pasted error), already length-capped.
    public var input: String?
    /// Folder (summarize) or file (draft write) the action targets.
    public var target: URL?
    public var fileContent: String?
    public var requiresApproval: Bool { kind.permission.requiresApproval }
}

public enum ActionValidationError: Error, Equatable, Sendable {
    case unknownAction(String)
    case forbidden(ActionKind)
    case shellDisabled
    case missingInput(String)
    case clipboardNotRequested
    case needsProject
    case unsafePath(String)
    case secretFile(String)
    case tooLarge(Int)

    public var message: String {
        switch self {
        case .unknownAction(let a): return "Kiki can't do “\(a)” yet."
        case .forbidden(let k): return "\(k.title) is not allowed. Kiki never deletes or overwrites files without review."
        case .shellDisabled: return "Running terminal commands is disabled in HeyKiki."
        case .missingInput(let why): return why
        case .clipboardNotRequested: return "Kiki only reads the clipboard when you ask about what you copied."
        case .needsProject: return "Choose a project folder first."
        case .unsafePath(let p): return "“\(p)” is outside the selected project."
        case .secretFile(let p): return "Kiki never reads or writes secret files like “\(p)”."
        case .tooLarge(let n): return "That's too much text (\(n) characters)."
        }
    }

    /// Whether retrying the same step can help (e.g. the user selects text, then retries).
    public var isRecoverable: Bool {
        switch self {
        case .missingInput, .needsProject: return true
        default: return false
        }
    }
}

public enum ActionValidator {
    public static let maxInputCharacters = 12_000
    public static let maxDraftCharacters = 64_000

    public static func validate(_ p: ActionProposal, context c: ActionContext) -> Result<ValidatedAction, ActionValidationError> {
        guard let kind = ActionKind(rawValue: p.action) else { return .failure(.unknownAction(p.action)) }
        switch kind.permission {
        case .shell: return .failure(.shellDisabled)
        case .destructiveForbidden: return .failure(.forbidden(kind))
        default: break
        }
        let summary = p.summary.isEmpty ? kind.title : p.summary
        func capped(_ s: String) -> Result<String, ActionValidationError> {
            s.count > maxInputCharacters ? .failure(.tooLarge(s.count)) : .success(s)
        }
        func nonEmpty(_ s: String?) -> String? {
            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        switch kind {
        case .explainSelection:
            guard let sel = nonEmpty(c.selectedText) else {
                return .failure(.missingInput("No selected text found. Select text and retry, or copy it and say “explain what I copied”."))
            }
            return capped(sel).map { ValidatedAction(kind: kind, summary: summary, input: $0) }
        case .explainClipboard:
            guard c.clipboardConsent else { return .failure(.clipboardNotRequested) }
            guard let clip = nonEmpty(c.clipboardText) else { return .failure(.missingInput("The clipboard has no text.")) }
            return capped(clip).map { ValidatedAction(kind: kind, summary: summary, input: $0) }
        case .summarizeFolder:
            guard let root = c.projectRoot else { return .failure(.needsProject) }
            return .success(ValidatedAction(kind: kind, summary: summary, target: root))
        case .diagnoseError:
            // Only text the user actually provided: pasted into Kiki, the request itself when it
            // contains an error, the clipboard on explicit request, then the selection.
            // Model-invented "error text" is never trusted.
            let inline = ErrorText.looksLikeError(c.utterance) ? c.utterance : nil
            let clip = c.clipboardConsent ? nonEmpty(c.clipboardText) : nil
            guard let text = nonEmpty(c.pastedText) ?? inline ?? clip ?? nonEmpty(c.selectedText) else {
                return .failure(.missingInput("Paste the error into the text box, select it, or copy it and say “diagnose the error I copied”."))
            }
            return capped(text).map { ValidatedAction(kind: kind, summary: summary, input: $0, target: c.projectRoot) }
        case .writeDraftFile:
            guard let root = c.projectRoot else { return .failure(.needsProject) }
            guard let rel = nonEmpty(p.arguments["path"]) else { return .failure(.missingInput("No file name was proposed.")) }
            let content = p.arguments["content"] ?? ""
            if content.count > maxDraftCharacters { return .failure(.tooLarge(content.count)) }
            switch PathSafety.resolve(rel, in: root) {
            case .failure(let e): return .failure(e)
            case .success(let url):
                return .success(ValidatedAction(kind: kind, summary: summary, target: url, fileContent: content))
            }
        case .deleteFile, .runShell:
            return .failure(.forbidden(kind))
        }
    }
}

// MARK: - Paths

public enum PathSafety {
    /// Resolves a model-proposed relative path inside `root`. Rejects absolute paths, `~`, `..`,
    /// symlink escapes and secret-looking names.
    public static func resolve(_ relative: String, in root: URL) -> Result<URL, ActionValidationError> {
        let rel = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        if rel.hasPrefix("/") || rel.hasPrefix("~") || rel.contains("\0") { return .failure(.unsafePath(rel)) }
        let comps = rel.split(separator: "/").map(String.init)
        if comps.isEmpty || comps.contains("..") || comps.contains(".") { return .failure(.unsafePath(rel)) }
        if comps.contains(where: { FolderRules.skippedDirectories.contains($0) }) { return .failure(.unsafePath(rel)) }
        if let name = comps.last, FolderRules.isSecretLooking(name) { return .failure(.secretFile(name)) }
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        let url = comps.reduce(base) { $0.appendingPathComponent($1) }.standardizedFileURL
        // Resolve symlinks on the deepest existing ancestor so a link can't point outside the project.
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path) && probe.pathComponents.count > base.pathComponents.count {
            probe = probe.deletingLastPathComponent()
        }
        let realProbe = probe.resolvingSymlinksInPath().path
        guard realProbe == base.path || realProbe.hasPrefix(base.path + "/") else { return .failure(.unsafePath(rel)) }
        guard url.path.hasPrefix(base.path + "/") else { return .failure(.unsafePath(rel)) }
        return .success(url)
    }
}

// MARK: - Keyword router (fallback when no model is available or the model reply is unusable)

public enum IntentRouter {
    public static func route(_ utterance: String) -> ActionProposal? {
        let u = utterance.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { u.contains($0) } }
        if has(["delete", "remove file", "rm -", "erase"]) { return ActionProposal(action: ActionKind.deleteFile.rawValue, source: "router") }
        if has(["run the command", "run command", "execute", "in the terminal", "shell"]) {
            return ActionProposal(action: ActionKind.runShell.rawValue, source: "router")
        }
        if has(["error", "exception", "stack trace", "traceback", "crash", "diagnose", "failed", "fails", "doesn't compile", "build fail"]) {
            return ActionProposal(action: ActionKind.diagnoseError.rawValue, summary: "Diagnose the error and suggest a fix", source: "router")
        }
        if ActionContext.mentionsClipboard(u) {
            return ActionProposal(action: ActionKind.explainClipboard.rawValue, summary: "Explain the copied text", source: "router")
        }
        // Whole words: "report" is not a repo.
        if u.range(of: "\\b(?:folder|project|repo|repository|directory|codebase|structure)s?\\b", options: .regularExpression) != nil {
            return ActionProposal(action: ActionKind.summarizeFolder.rawValue, summary: "Summarize the project's structure", source: "router")
        }
        // "explain what a race condition is" is a question for Kiki, not a request about selected text:
        // only route to the selection when the request points at something ("this", "that", "selected"…).
        let pointsAtSomething = has(["selected", "selection", "highlighted", "this ", "that ", "these", "those", "what does this", "what is this"]) || u.hasSuffix("this") || u.hasSuffix("that")
        if pointsAtSomething && has(["explain", "selected", "selection", "highlighted", "what does this", "what is this", "mean"]) {
            return ActionProposal(action: ActionKind.explainSelection.rawValue, summary: "Explain the selected text", source: "router")
        }
        return nil
    }
}

public enum ErrorText {
    /// File names the error points at ("src/checkout.ts:14"), to tell whether it is about the project you picked.
    public static func files(in text: String) -> [String] {
        let pattern = "[A-Za-z0-9_\\-./]+\\.(?:swift|tsx?|jsx?|py|go|rs|java|kt|rb|cpp|cc|c|h|mm|m|json|toml|ya?ml|xml|gradle|sh|php|cs|css|html|lock)\\b"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// True when the text itself looks like a pasted error/log rather than a short spoken request.
    public static func looksLikeError(_ text: String) -> Bool {
        let t = text.lowercased()
        let markers = ["error:", "error[", "exception", "traceback", "fatal", "panic", "undefined", "cannot find",
                       "not found", "failed", "segmentation", "typeerror", "referenceerror", "syntaxerror", " at line", ".swift:", ".js:", ".ts:", ".py\""]
        let hasMarker = markers.contains { t.contains($0) }
        return hasMarker && (text.contains("\n") || text.count > 60)
    }
}
