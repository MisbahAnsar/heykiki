import Foundation

/// Every question Kiki answered and what she said, kept on this Mac (never sent anywhere on its own) so past chats can
/// be read again and Kiki can be reminded of them when the user asks what they talked about.
public struct ChatLog: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var question: String
        public var answer: String
        public var at: Date
        /// The pages of an answer from the web. Older chats don't have the field.
        public var sources: [WebSource]?
        public init(id: String = UUID().uuidString, question: String, answer: String, at: Date, sources: [WebSource]? = nil) {
            self.id = id; self.question = question; self.answer = answer; self.at = at; self.sources = sources
        }
    }

    public static let maxEntries = 200
    static let maxChars = 2_000

    public private(set) var entries: [Entry] = []

    public init(entries: [Entry] = []) {
        self.entries = Array(entries.suffix(Self.maxEntries))
    }

    public mutating func add(question: String, answer: String, sources: [WebSource] = [], at: Date = Date()) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines), a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !a.isEmpty else { return }
        entries.append(Entry(question: String(q.prefix(Self.maxChars)), answer: String(a.prefix(Self.maxChars)), at: at, sources: sources.isEmpty ? nil : sources))
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
    }

    public mutating func clear() { entries = [] }

    public var newestFirst: [Entry] { entries.reversed() }

    /// Earlier chats for the model, oldest first, shortened so they never crowd out the question.
    public func recallBlock(before: Date, limit: Int = 6, maxChars: Int = 1_200) -> String {
        let past = entries.filter { $0.at < before }.suffix(limit)
        guard !past.isEmpty else { return "" }
        var lines: [String] = []
        let each = max(60, maxChars / max(1, past.count) / 2)
        for e in past {
            let day = e.at.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            let who = e.sources == nil ? "Kiki" : "Kiki (from web pages)"
            lines.append("[\(day)] User: \(String(e.question.prefix(each))) | \(who): \(String(e.answer.prefix(each)))")
        }
        var block = lines.joined(separator: "\n")
        if block.count > maxChars { block = String(block.suffix(maxChars)) }
        return "Earlier chats with this user (for context only):\n" + block + "\n"
    }
}

/// The user is asking Kiki to remember something from an earlier chat.
public enum ChatMemory {
    private static let cues = [
        "remember", "earlier", "last time", "before", "previous", "we talked", "we spoke", "we discussed", "you said",
        "you told me", "i told you", "i said", "i asked", "our chat", "our conversation", "past chat", "past conversation",
        "chat history", "conversation history", "what did we", "what were we",
    ]

    public static func wantsRecall(_ question: String) -> Bool {
        let q = question.lowercased().replacingOccurrences(of: "’", with: "'")
        return cues.contains { q.contains($0) }
    }
}
