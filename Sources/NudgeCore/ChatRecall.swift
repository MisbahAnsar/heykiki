import Foundation

/// Answers questions about chats already kept on this Mac, without asking the model.
public enum ChatRecall {
    private static let stop: Set<String> = [
        "the", "a", "an", "my", "your", "our", "last", "about", "that", "this", "those", "them",
        "what", "did", "you", "we", "say", "said", "ask", "asked", "talk", "talked", "remember",
    ]

    public static func isClear(_ text: String) -> Bool {
        clean(text).range(of: #"^(?:please )?(?:forget|clear|delete) (?:the |our |my )?(?:last )?(?:chats|chat history|conversation)$"#,
                          options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A spoken answer from saved chats, or nil when this is not a memory question.
    public static func answer(_ text: String, chats: [ChatLog.Entry]) -> String? {
        let q = clean(text)
        if isClear(q) {
            return chats.isEmpty ? "There are no saved chats to clear." : "Okay, I cleared the last chats."
        }
        guard isRecall(q) else { return nil }
        guard let last = chats.last else { return "I don't have an earlier chat yet." }

        if matches(q, #"^(?:what did i (?:just |last )?ask(?: you)?(?: before)?|what was my last (?:question|chat)|what did i (?:just |last )?say|do you remember what i (?:just )?(?:asked|said))$"#) {
            return "You asked: \(last.question)"
        }
        if matches(q, #"^(?:what did you (?:just |last )?(?:say|answer)|what was your last (?:answer|reply))$"#) {
            return "I said: \(last.answer)"
        }
        if let topic = capture(q, #"^(?:what did (?:i|you|we) (?:say|talk|ask) about|do you remember(?: what i asked about)?) (.+)$"#) {
            let words = topicWords(topic)
            guard !words.isEmpty else { return recap(chats) }
            if let hit = find(chats, words: words) {
                return "About \(topic), you asked \(hit.question). I said \(hit.answer)"
            }
            return "I don't have that in the last chats."
        }
        return recap(chats)
    }

    private static func isRecall(_ q: String) -> Bool {
        matches(q, #"^(?:what did i (?:just |last )?ask(?: you)?(?: before)?|what was my last (?:question|chat)|what did i (?:just |last )?say|do you remember what i (?:just )?(?:asked|said))$"#)
            || matches(q, #"^(?:what did you (?:just |last )?(?:say|answer)|what was your last (?:answer|reply))$"#)
            || matches(q, #"^(?:what were we talking about|what did we talk about(?: last)?|what have we (?:talked|been talking) about|recap (?:the |our )?(?:last )?chats|tell me the last chats)$"#)
            || matches(q, #"^(?:what did (?:i|you|we) (?:say|talk|ask) about|do you remember(?: what i asked about)?) (.+)$"#)
    }

    private static func recap(_ chats: [ChatLog.Entry]) -> String {
        if chats.count == 1 { return "You asked \(chats[0].question). I said \(chats[0].answer)" }
        let recent = chats.suffix(5).map(\.question)
        return "Recently you asked: \(recent.joined(separator: "; "))."
    }

    private static func find(_ chats: [ChatLog.Entry], words: [String]) -> ChatLog.Entry? {
        var best: ChatLog.Entry?
        var score = 0
        for chat in chats.reversed() {
            let n = words.filter { chat.question.localizedCaseInsensitiveContains($0) || chat.answer.localizedCaseInsensitiveContains($0) }.count
            if n > score { score = n; best = chat }
        }
        return score == 0 ? nil : best
    }

    private static func topicWords(_ needle: String) -> [String] {
        needle.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { $0.count >= 3 && !stop.contains($0.lowercased()) }
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func capture(_ text: String, _ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
