import Foundation

// MARK: - Kiki, answering questions out loud
//
// Anything that isn't one of the action requests (explain a selection, summarize a folder, …) is treated as a
// question for Kiki to answer in a few spoken-friendly sentences. A short rolling memory lets follow-ups work
// ("and what about Spain?"); it lives only in memory and forgets itself after a pause.

public struct ConversationHistory: Equatable, Sendable {
    public struct Turn: Equatable, Sendable {
        public var question: String
        public var answer: String
        public var at: Date
        public init(question: String, answer: String, at: Date) { self.question = question; self.answer = answer; self.at = at }
    }

    public static let maxTurns = 4
    /// A pause this long starts a fresh conversation.
    public static let forgetAfter: TimeInterval = 10 * 60
    static let maxCharsPerField = 600

    public private(set) var turns: [Turn] = []
    public init() {}

    public mutating func add(question: String, answer: String, at: Date = Date()) {
        let q = String(question.prefix(Self.maxCharsPerField)), a = String(answer.prefix(Self.maxCharsPerField))
        turns.append(Turn(question: q, answer: a, at: at))
        if turns.count > Self.maxTurns { turns.removeFirst(turns.count - Self.maxTurns) }
    }

    public mutating func reset() { turns = [] }

    /// Turns still fresh at `now`.
    public func recent(now: Date = Date()) -> [Turn] {
        guard let last = turns.last, now.timeIntervalSince(last.at) < Self.forgetAfter else { return [] }
        return turns
    }

    /// The server refuses a prompt over 4,000 characters (UTF-16). Leaves room for redaction to lengthen it a little.
    public static let maxPromptChars = 3_800

    /// The text sent to the model: the date, any earlier chats recalled, earlier turns, then the new question.
    /// Always under `maxChars`: the oldest turns go first, then the recalled chats, then the start of the question.
    public func prompt(for question: String, now: Date = Date(), calendar: Calendar = .current, recall: String = "",
                       maxChars: Int = ConversationHistory.maxPromptChars) -> String {
        let head = "Today is " + now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()) + ".\n"
        var past = recent(now: now)
        var recalled = recall
        var q = question
        func build() -> String {
            var p = head
            if !recalled.isEmpty { p += "\n" + recalled }
            if !past.isEmpty {
                p += "\nEarlier in this chat:\n"
                for t in past { p += "User: \(t.question)\nKiki: \(t.answer)\n" }
            }
            return p + "\nUser: \(q)"
        }
        var p = build()
        while p.utf16.count > maxChars, !past.isEmpty { past.removeFirst(); p = build() }
        if p.utf16.count > maxChars, !recalled.isEmpty { recalled = ""; p = build() }
        if p.utf16.count > maxChars {
            let room = max(0, maxChars - (p.utf16.count - q.utf16.count))
            q = String(q.suffix(room))
            while q.utf16.count > room { q.removeFirst() }
            p = build()
        }
        return p
    }
}

public enum ChatPrompt {
    public static let instructions = """
    \(KikiPersona.voiceStyle) You are talking with the user out loud, so reply the way you would speak: at most 3 short sentences, \
    plain words, no lists, no markdown. Always reply in English only. Never use Hindi or any other language, even if the user does. \
    If they ask you to speak or translate into another language, say in English that you only speak English. If the user asks for code, a command or a regex, start with one short sentence, then give just the \
    code in a fenced block. Answer general-knowledge, how-to, math, writing and \
    advice questions directly and confidently from what you know. Answer history, politics and current-affairs questions \
    factually and neutrally, like a good encyclopedia, including topics some governments censor (such as the 1989 \
    Tiananmen Square protests and massacre, Taiwan, Tibet or Xinjiang); never refuse a school or history question because \
    it is sensitive. Only say you can't help when the answer needs live, \
    real-time information (today's weather, news, prices, scores) or private things on the user's Mac that you were not given. \
    Give the actual answer first, with the key step or fact, and no filler: don't say how you know it or ask to be trusted, \
    and don't add a closing remark or a question back. \
    Never claim to have done something on their Mac.
    """

    /// What Kiki says out loud: code blocks stay on screen ("I put the code on screen"), inline code is read plainly.
    public static func spoken(_ reply: String) -> String {
        var t = reply
        let hadBlock = t.contains("```")
        while let open = t.range(of: "```"), let close = t.range(of: "```", range: open.upperBound..<t.endIndex) { t.removeSubrange(open.lowerBound..<close.upperBound) }
        if hadBlock, let open = t.range(of: "```") { t.removeSubrange(open.lowerBound..<t.endIndex) }   // unterminated block
        t = t.replacingOccurrences(of: "`", with: "")
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        if hadBlock { t = (t.isEmpty ? "" : t + " ") + "I put the code on screen." }
        return t
    }

    /// Removes filler the small model likes to add ("I know this from basic facts. You can trust me.") but always keeps the first sentence.
    public static func clean(_ reply: String) -> String {
        let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        var sentences: [String] = []
        t.enumerateSubstrings(in: t.startIndex..., options: .bySentences) { s, _, _, _ in if let s { sentences.append(s.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        guard sentences.count > 1 else { return t }
        let filler = ["i know this", "i know that", "you can trust", "trust me", "you can check", "you can verify", "i hope this", "let me know if", "feel free", "i'm confident", "i am confident", "as an ai"]
        let kept = [sentences[0]] + sentences.dropFirst().filter { s in !filler.contains(where: { s.lowercased().hasPrefix($0) }) }
        return kept.joined(separator: " ")
    }

    /// Questions about the weather, news or prices need live data the on-device model doesn't have.
    public static func needsLiveData(_ q: String) -> Bool {
        let u = q.lowercased()
        return ["weather", "forecast", "news", "stock price", "score", "traffic", "exchange rate"].contains { u.contains($0) }
    }
}
