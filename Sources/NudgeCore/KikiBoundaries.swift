import Foundation

/// Local personality and safety checks that run before any model. Affection stays friendly,
/// romance is declined, and a directed insult is silent.
public enum KikiBoundaries {
    public enum Outcome: Equatable, Sendable {
        /// Stop speech and show nothing.
        case silent
        /// A short approved line. Never a romantic reply.
        case say(String)
    }

    public static let affectionPool = [
        "Oh, you made my day!",
        "That's really sweet of you!",
        "Aww, I appreciate that!",
        "That's kind of you!",
        "Glad I could help!",
    ]

    public static let romanceLines = [
        "I'm here as your little productivity assistant.",
        "I'm always happy to help with your day.",
        "Let's get back to what you need.",
    ]

    /// Last affection or romance line, so the next one can differ.
    private static var lastLine: String?

    public static func outcome(for utterance: String) -> Outcome? {
        if isDirectedAbuse(utterance) { return .silent }
        if let line = romance(for: utterance) { return .say(line) }
        if let line = affection(for: utterance) { return .say(line) }
        return nil
    }

    /// Insults aimed at Kiki. A swear inside a task, a note, or a question is not abuse.
    public static func isDirectedAbuse(_ utterance: String) -> Bool {
        let raw = utterance.lowercased()
        if isProtectedPayload(raw) { return false }
        let text = normalizeAbuse(raw)
        let words = tokens(text)
        guard !words.isEmpty else { return false }
        let key = words.joined(separator: " ")
        let directed = [
            "fuck you", "fuck off", "go fuck yourself", "you bitch", "shut up bitch",
            "youre an idiot", "you are an idiot", "stupid kiki", "youre useless", "you are useless",
            "you stupid", "dumb kiki", "kiki you idiot", "screw you", "piss off",
        ]
        if directed.contains(where: { key == $0 || key.hasPrefix($0 + " ") || key.hasSuffix(" " + $0) || key.contains(" " + $0 + " ") }) {
            return leftoverIsOnlyAbuse(words)
        }
        let bag = Set(words)
        if bag.contains("bitch"), bag.contains("you") || bag.contains("kiki") { return leftoverIsOnlyAbuse(words) }
        if bag.contains("idiot") || bag.contains("useless") || bag.contains("stupid"),
           bag.contains("you") || bag.contains("kiki") || bag.contains("youre") {
            return leftoverIsOnlyAbuse(words)
        }
        return false
    }

    public static func affection(for utterance: String) -> String? {
        let words = tokens(normalize(utterance))
        guard !words.isEmpty, words.count <= 12 else { return nil }
        let bag = Set(words)
        if bag.contains("song") || bag.contains("playlist") || bag.contains("letter") || bag.contains("note") { return nil }
        let loveYou = bag.contains("love") && bag.contains("you")
        let likeYou = bag.contains("like") && bag.contains("you") && (bag.contains("i") || bag.contains("really"))
        let cute = (bag.contains("cute") || bag.contains("sweet") || bag.contains("helpful") || bag.contains("adore"))
            && (bag.contains("you") || bag.contains("youre") || bag.contains("kiki"))
        let favorite = bag.contains("favorite") || bag.contains("favourite")
        guard loveYou || likeYou || cute || (favorite && (bag.contains("you") || bag.contains("youre"))) else { return nil }
        let allowed: Set<String> = [
            "i", "love", "like", "you", "kiki", "really", "so", "much", "very", "youre", "are", "cute", "sweet",
            "helpful", "adore", "my", "favorite", "favourite", "hey", "hi", "please", "thanks",
        ]
        guard bag.isSubset(of: allowed) else { return nil }
        return pick(affectionPool, utterance)
    }

    public static func romance(for utterance: String) -> String? {
        let words = tokens(normalize(utterance))
        guard !words.isEmpty, words.count <= 14 else { return nil }
        let key = words.joined(separator: " ")
        let phrases = [
            "do you love me", "do you like me", "say you love me", "tell me you love me",
            "marry me", "will you marry me", "be my girlfriend", "be my boyfriend",
            "be my wife", "be my husband", "i want you", "kiss me", "are you in love with me",
        ]
        guard phrases.contains(where: { key == $0 || key.hasSuffix(" " + $0) || key.hasPrefix($0 + " ") }) else { return nil }
        return pick(romanceLines, utterance)
    }

    /// Replace a model reply that claims a romantic relationship.
    public static func sanitizedReply(_ reply: String) -> String {
        let t = reply.lowercased().replacingOccurrences(of: "’", with: "'")
        let banned = [
            "i love you too", "i love you", "i'm in love with you", "i am in love with you",
            "i miss you", "i'm yours", "i am yours", "you're mine", "you are mine",
            "i'll be your girlfriend", "i will be your girlfriend", "i'll marry you",
        ]
        if banned.contains(where: { t.contains($0) }) { return romanceLines[0] }
        return reply
    }

    public static var spokenLines: [String] { affectionPool + romanceLines }

    // MARK: - Matching

    /// Same words always pick the same line, so the voice fetched while she listens is the line she says.
    private static func pick(_ pool: [String], _ utterance: String) -> String {
        let sum = utterance.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
        let line = pool[abs(sum) % pool.count]
        lastLine = line
        return line
    }

    private static func isProtectedPayload(_ raw: String) -> Bool {
        let markers = ["note this", "take a note", "write this down", "remind me", "what does", "open ", "play ", "search "]
        return markers.contains { raw.contains($0) }
    }

    private static func leftoverIsOnlyAbuse(_ words: [String]) -> Bool {
        let filler: Set<String> = [
            "hey", "kiki", "please", "you", "youre", "are", "an", "a", "the", "so", "just",
            "fuck", "fucking", "off", "yourself", "go", "shut", "up", "bitch", "idiot",
            "stupid", "useless", "dumb", "screw", "piss",
        ]
        return Set(words).isSubset(of: filler)
    }

    private static func normalize(_ utterance: String) -> String {
        utterance.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "'", with: "")
    }

    private static func normalizeAbuse(_ utterance: String) -> String {
        normalize(utterance)
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "@", with: "a")
            .replacingOccurrences(of: "$", with: "s")
            .replacingOccurrences(of: "0", with: "o")
    }

    static func tokens(_ utterance: String) -> [String] {
        utterance.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { !$0.isEmpty }
    }
}
