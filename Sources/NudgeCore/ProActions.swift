import Foundation

// MARK: - Acting on text: typing into inputs, rewriting a selection, "that" follow-ups, voice timers

public enum PasteSource: Equatable, Sendable {
    /// Exactly what the user dictated: "type hello world".
    case literal(String)
    /// The last thing Kiki produced (answer, draft, rewrite): "paste that".
    case lastOutput
    /// Whatever is on the clipboard: plain ⌘V.
    case clipboard
}

public struct TransformRequest: Equatable, Sendable {
    public var instruction: String
    /// Replace the selected text with the result (after approval) instead of only showing/copying it.
    public var replace: Bool
    public init(instruction: String, replace: Bool) { self.instruction = instruction; self.replace = replace }
}

public enum PasteParser {
    private static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'`.,:;"))
    }

    /// "paste that into the input", "type hello world", "type: LGTM, shipping now", "paste what I copied".
    public static func parse(_ utterance: String) -> PasteSource? {
        let raw = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = raw.lowercased()
        let targets = ["in the input", "into the input", "in the box", "into the box", "in the field", "into the field", "in the text box", "into the text box",
                       "in the chat", "into the chat", "in the prompt", "into the prompt", "in the editor", "into the editor", "in the message box",
                       "into the message box", "in the search", "into the search", "in the terminal", "into the terminal", "where my cursor is", "at my cursor",
                       "here", "there", "in my input", "into my input", "where i'm typing", "where i am typing", "in the comment box", "in the textbox"]
        var rest = u
        for t in targets { rest = rest.replacingOccurrences(of: " " + t, with: "") }
        rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,"))
        let verbs = ["paste", "type", "enter", "insert", "put", "write"]
        guard let verb = verbs.first(where: { rest.hasPrefix($0 + " ") || rest.hasPrefix($0 + ":") || rest == $0 }) else {
            // "can you paste that", "please type this"
            for lead in ["can you ", "could you ", "please ", "kiki ", "hey kiki "] where rest.hasPrefix(lead) {
                return parse(String(raw.dropFirst(lead.count)))
            }
            return nil
        }
        let after = String(rest.dropFirst(verb.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        let anaphors: Set<String> = ["", "this", "that", "it", "this stuff", "that stuff", "this text", "that text", "this in", "that in", "the reply", "the answer",
                                     "the code", "the draft", "the message", "the response", "the result", "the summary", "the rewrite", "the snippet", "the command",
                                     "the text", "this for me", "that for me", "it for me", "this here", "that here"]
        let clipboardWords = ["what i copied", "what i just copied", "the clipboard", "my clipboard", "the last thing i copied", "what's copied", "whatever i copied", "copied text", "copied"]
        if verb == "put" || verb == "write" || verb == "enter" || verb == "insert" {
            // These verbs need an explicit target word, otherwise "write a message" is a drafting request.
            guard targets.contains(where: { u.contains($0) }) || after.hasPrefix("this ") || after.hasPrefix("that ") else { return nil }
            if after.hasPrefix("this ") || after.hasPrefix("that ") { return anaphors.contains(clean(String(after.dropFirst(5)))) ? .lastOutput : nil }
        }
        if clipboardWords.contains(where: { after.contains($0) }) { return .clipboard }
        if anaphors.contains(after) { return .lastOutput }
        // literal: text after a colon or quotes, else everything after the verb in the original casing
        if let r = raw.range(of: ":") {
            let t = clean(String(raw[r.upperBound...])); if t.count >= 1 { return .literal(t) }
        }
        if let q = raw.range(of: "[\"“'](.+)[\"”']", options: .regularExpression) {
            let t = clean(String(raw[q])); if !t.isEmpty { return .literal(t) }
        }
        if verb == "type" || verb == "paste" {
            var original = raw
            for lead in ["can you ", "could you ", "please ", "kiki ", "hey kiki "] where original.lowercased().hasPrefix(lead) { original = String(original.dropFirst(lead.count)) }
            let t = String(original.dropFirst(verb.count)).trimmingCharacters(in: .whitespaces)
            var text = t
            for target in targets { text = text.replacingOccurrences(of: " " + target, with: "", options: .caseInsensitive) }
            text = clean(text)
            if !text.isEmpty && !anaphors.contains(text.lowercased()) { return .literal(text) }
        }
        return nil
    }
}

public enum TransformParser {
    private static let verbs = ["rewrite", "rephrase", "reword", "reformulate", "paraphrase", "shorten", "simplify", "proofread", "polish", "improve", "tighten", "expand",
                                "translate", "fix the grammar", "fix grammar", "fix the spelling", "fix spelling", "fix the typos", "fix typos", "fix the wording",
                                "correct the grammar", "correct grammar", "correct the spelling", "correct spelling", "make this", "make it", "make that", "make what", "make the text", "make my ", "make the copied",
                                "turn this into", "turn it into", "convert this to", "convert it to", "add comments", "add docstring", "add a docstring", "add types",
                                "summarize this", "summarise this", "tldr", "tl;dr", "commit message", "pr description", "pull request description", "changelog entry",
                                "write a docstring", "write docs for", "write a test for", "write tests for", "add error handling", "refactor this", "clean this up",
                                "explain this in simple", "format this", "make this into", "bullet points", "turn this into bullet"]
    private static let adjectives = ["shorter", "longer", "polite", "politer", "formal", "informal", "casual", "friendlier", "friendly", "clearer", "clear", "concise",
                                     "professional", "better", "simpler", "simple", "nicer", "direct", "warmer", "stronger", "softer", "confident", "bullet", "a list",
                                     "more ", "less ", "sound ", "easier", "readable", "punchier", "positive", "neutral"]
    private static let folderWords = ["folder", "project", "repo", "directory", "codebase", "structure"]

    /// Is this a request to transform text the user selected / copied / just got from Kiki?
    public static func parse(_ utterance: String) -> TransformRequest? {
        let u = utterance.lowercased()
        if folderWords.contains(where: u.contains) { return nil }
        if u.range(of: "^(?:please |can you |could you )?translate (?!(?:this|that|it|these|those|the (?:selected|highlighted|text|selection)|my|what)\\b).+ (?:in|into|to) [a-z]+[.?!]?$", options: .regularExpression) != nil { return nil }
        guard verbs.contains(where: u.contains) else { return nil }
        // "make this/it/that" only counts with a quality word ("make this shorter"), not "make this work".
        let makeOnly = ["make this", "make it", "make that"].contains { u.contains($0) } && !verbs.dropLast(0).filter { !$0.hasPrefix("make ") }.contains(where: u.contains)
        if makeOnly && !adjectives.contains(where: u.contains) { return nil }
        // Things that only produce new text to look at / copy, not edit the selection in place:
        let showOnly = ["commit message", "pr description", "pull request description", "changelog entry", "summarize", "summarise", "tldr", "tl;dr", "write a test", "write tests",
                        "write docs", "explain"].contains(where: u.contains)
        let noReplace = u.contains("don't replace") || u.contains("do not replace") || u.contains("just show") || u.contains("copy it") || u.contains("copy the result")
        return TransformRequest(instruction: utterance.trimmingCharacters(in: .whitespacesAndNewlines), replace: !(showOnly || noReplace))
    }
}

public enum LastOutputIntent {
    public static func isCopyThat(_ utterance: String) -> Bool {
        let u = utterance.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        let exact = ["copy that", "copy it", "copy this", "copy the code", "copy the answer", "copy the reply", "copy the result", "copy the draft", "copy the snippet", "copy the command",
                     "copy that to my clipboard", "put that on my clipboard", "put it on my clipboard", "save that to my clipboard"]
        for lead in ["", "can you ", "could you ", "please ", "kiki "] where exact.contains(lead + u) || (u.hasPrefix(lead) && exact.contains(String(u.dropFirst(lead.count)))) { return true }
        return false
    }

    public static func isRepeat(_ utterance: String) -> Bool {
        let u = utterance.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        return ["say that again", "repeat that", "repeat it", "what did you say", "say it again", "come again", "can you repeat that", "could you repeat that", "say that once more", "again please"].contains(u)
    }
}

public enum TimerParser {
    /// "set a timer for 10 minutes", "start a 25 minute focus timer", "timer for half an hour", "stop the timer". 0 = stop.
    public static func minutes(_ utterance: String) -> Int? {
        let u = NaturalDate.normalizeRelative(utterance.lowercased().replacingOccurrences(of: " for ", with: " in ").replacingOccurrences(of: "timer for", with: "timer in"))
        let timeMe = u.range(of: "\\btime me\\b|\\b(?:start|begin|set) (?:a |an )?(?:\\d{1,3}[ -]?(?:minute|min|hour)s? )?(?:focus|countdown)\\b|\\bfocus (?:in|on me for) \\d", options: .regularExpression) != nil
        guard u.contains("timer") || u.contains("pomodoro") || timeMe else { return nil }
        if ["stop the timer", "cancel the timer", "stop my timer", "cancel my timer", "end the timer", "clear the timer", "stop timer", "cancel timer"].contains(where: u.contains)
            || u.range(of: "\\b(?:stop|cancel|end|clear|kill|turn off|switch off)\\s+(?:the |my |this |that )?(?:focus |pomodoro |countdown )?timer\\b|\\btimer off\\b",
                       options: .regularExpression) != nil { return 0 }
        guard ["set", "start", "begin", "run", "put", "give", "create", "need", "make", "pomodoro", "timer in", "timer of", "new timer", "time me", "focus"].contains(where: u.contains) else { return nil }
        if let re = try? NSRegularExpression(pattern: "(\\d{1,3})\\s?-?\\s?(minutes?|mins?|hours?|hrs?)", options: []),
           let m = re.firstMatch(in: u, range: NSRange(u.startIndex..., in: u)),
           let nr = Range(m.range(at: 1), in: u), let ur = Range(m.range(at: 2), in: u), let n = Int(u[nr]) {
            let minutes = u[ur].hasPrefix("h") ? n * 60 : n
            return min(180, max(1, minutes))
        }
        if u.contains("pomodoro") || u.contains("focus timer") { return 25 }
        return nil
    }
}

public enum TransformOutput {
    /// Cleans a model answer meant to be pasted: removes "Here's the rewritten text:" intros and a fence around the whole answer
    /// (unless the original text was itself code).
    public static func clean(_ out: String, original: String) -> String {
        var t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = t.components(separatedBy: "\n")
        if let first = lines.first?.lowercased(), lines.count > 1,
           (first.hasPrefix("here") || first.hasPrefix("sure") || first.hasPrefix("certainly") || first.hasPrefix("okay")), first.hasSuffix(":") {
            lines.removeFirst(); t = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if t.hasPrefix("```"), t.hasSuffix("```"), !original.contains("```"), t.filter({ $0 == "`" }).count == 6 {
            var inner = t.components(separatedBy: "\n")
            inner.removeFirst(); if inner.last?.hasPrefix("```") == true { inner.removeLast() }
            t = inner.joined(separator: "\n")
        }
        if t.count >= 2, let f = t.first, let l = t.last, (f == "\"" && l == "\"") || (f == "“" && l == "”"), !original.hasPrefix("\"") { t = String(t.dropFirst().dropLast()) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum TransformGuard {
    static func normalized(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// True when the model handed the text back unchanged (ignoring case, spacing and punctuation).
    public static func isUnchanged(original: String, result: String) -> Bool {
        let a = normalized(original)
        return !a.isEmpty && a == normalized(result)
    }

    /// Extra guidance for requests the small model tends to answer with the same text ("make it trendier").
    public static func hints(for instruction: String) -> String {
        let u = instruction.lowercased()
        var out: [String] = []
        if ["trend", "viral", "catchy", "engaging", "punchy", "hook", "attention", "spicy", "bold", "exciting"].contains(where: u.contains) {
            out.append("Make it noticeably more engaging: open with a stronger hook, use a modern casual tone and a punchier rhythm. You may add at most 2 relevant hashtags and at most 2 emoji. Keep the meaning and facts. If the original is under 280 characters, stay under 280.")
        }
        if ["tweet", "post", "caption", "thread"].contains(where: u.contains) { out.append("It is a social media post: keep it short and natural, not corporate.") }
        out.append("The result must be clearly different in wording from the original text.")
        return out.joined(separator: " ")
    }

    public static let retryNote = "Your last answer was identical to the text. Rewrite it so the wording is clearly different while keeping the meaning."
}
