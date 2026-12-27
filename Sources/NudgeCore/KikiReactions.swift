import Foundation

/// Expressive ghost mood and optional cooldown-gated secret reactions for a turn.
/// Pure logic ported from KikiforWindows KikiReactionEngine.
public enum KikiReactionMood: String, Equatable, Sendable {
    case neutral, happy, warm, playful, focused, surprised
}

public struct KikiReaction: Equatable, Sendable {
    public let mood: KikiReactionMood
    public let secretID: String?
    public let note: String?

    public init(mood: KikiReactionMood, secretID: String? = nil, note: String? = nil) {
        self.mood = mood
        self.secretID = secretID
        self.note = note
    }
}

public struct KikiReactionEngine: Sendable {
    public static let secretCooldownSeconds: TimeInterval = 300
    private var lastFired: [String: Date] = [:]

    public init() {}

    public mutating func resolve(heard: String, answer: String, secretsEnabled: Bool = true, now: Date = Date()) -> KikiReaction {
        let q = heard.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answer.lowercased()

        if secretsEnabled {
            let secrets: [(id: String, match: String, mood: KikiReactionMood, note: String)] = [
                ("boo", "boo", .surprised, "Boo!"),
                ("ghost-highfive", "high five", .playful, "High five"),
                ("good-ghost", "good ghost", .happy, "Happy ghost"),
            ]
            for s in secrets where q == s.match || q.contains(" " + s.match) || q.hasPrefix(s.match + " ") {
                if let prev = lastFired[s.id], now.timeIntervalSince(prev) < Self.secretCooldownSeconds {
                    break
                }
                lastFired[s.id] = now
                return KikiReaction(mood: s.mood, secretID: s.id, note: s.note)
            }
        }

        if q.contains("thank") || q.contains("awesome") || q.contains("great job") {
            return KikiReaction(mood: .happy)
        }
        if q.contains("joke") || q.contains("funny") || a.contains("haha") {
            return KikiReaction(mood: .playful)
        }
        if q.contains("timer") || q.contains("focus") || q.contains("snap") {
            return KikiReaction(mood: .focused)
        }
        if q.contains("hello") || q.hasPrefix("hi") || q.contains("good morning") {
            return KikiReaction(mood: .warm)
        }
        return KikiReaction(mood: .neutral)
    }
}
