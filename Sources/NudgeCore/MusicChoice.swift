import Foundation

/// "Play another song": they want different music but haven't said what. Kiki asks, and the next thing said is the
/// answer. Pure, so both halves of that exchange are tested without a player.
public enum MusicChoice {
    public static let question = "Sure. What would you like to hear?"
    public static let keepReply = "Okay, I'll leave it on."
    /// How long after her question the next request still counts as the answer.
    public static let answerLifetime: TimeInterval = 30

    public enum Answer: Equatable, Sendable {
        /// Search for this and play it.
        case play(String)
        /// "Anything": skip to the next track.
        case next
        /// "Never mind": leave the music as it is.
        case keep
        /// Something else entirely ("what time is it"): handle it as an ordinary request.
        case unrelated
    }

    /// "Play another music", "change the song", "play something else". Not "next song" or "skip", which already say
    /// what to do, and not "play another song by …", which says what to play.
    public static func isVagueChange(_ utterance: String) -> Bool {
        let t = plain(utterance)
        let kind = "(?:song|songs|track|music|one)"
        let other = "(?:another|a different|some different|different|some other|other|new|a new)"
        let patterns = [
            "^(?:play|put on|start)(?: me)? \(other)(?: \(kind))?$",
            "^(?:play|put on)(?: me)? (?:something|anything) (?:else|different|new)$",
            "^(?:change|switch)(?: the| this)? (?:song|track|music)$",
            "^(?:another|a different|different|some other|other) (?:song|track|music)$",
            "^something else$",
            "^i (?:don't|dont|do not) (?:like|want) this (?:song|track|music)$",
        ]
        return patterns.contains { t.range(of: $0, options: .regularExpression) != nil }
    }

    /// Her reply asks what to play (the model's own wording), so what's said next is the answer.
    public static func asksWhatToPlay(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.hasSuffix("?") else { return false }
        let last = t.split(whereSeparator: { ".!".contains($0) }).last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? t
        guard last.range(of: "\\b(what|which)\\b", options: .regularExpression) != nil else { return false }
        return last.range(of: "\\b(music|song|songs|artist|playlist|hear|listen|play)\\b", options: .regularExpression) != nil
    }

    public static func answer(_ utterance: String) -> Answer {
        let t = plain(utterance)
        guard !t.isEmpty else { return .unrelated }
        let keep: Set<String> = ["never mind", "nevermind", "nothing", "no", "no thanks", "no thank you", "leave it", "leave it on",
                                 "forget it", "cancel", "keep this", "keep this one", "keep it", "it's fine", "its fine",
                                 "no it's fine", "no its fine", "nothing else", "this is fine"]
        if keep.contains(t) { return .keep }
        let next: Set<String> = ["next", "next one", "next song", "the next one", "anything", "anything else", "any", "any one",
                                 "anyone", "any song", "any music", "whatever", "you pick", "you choose", "your choice",
                                 "surprise me", "random", "something random", "skip", "skip it", "play anything",
                                 "play something", "something else", "another one", "just play something"]
        if next.contains(t) || isVagueChange(t) { return .next }
        if QuickAnswer.kind(utterance) != nil || IntentRouter.route(utterance) != nil { return .unrelated }
        switch ProIntentRouter.route(utterance) {
        case .control(let actions)?:
            // "Play some music": any song will do. "Resume", "continue": the one that was on.
            if actions == [.media(.play)] {
                return ["resume", "continue", "unpause"].contains(where: t.hasPrefix) || t == "play" ? .keep : .next
            }
            guard actions.count == 1, case .playMusic(let q, _) = actions[0] else { return .unrelated }
            return named(q)
        case .some: return .unrelated
        case nil: break
        }
        let first = t.split(separator: " ").first.map(String.init) ?? ""
        if ["what", "what's", "whats", "who", "when", "where", "why", "how", "is", "are", "do", "does", "open", "search",
            "set", "remind", "save", "pause", "stop", "mute", "turn", "close"].contains(first), !t.hasPrefix("how about") {
            return .unrelated
        }
        // "Yes"/"okay" alone isn't a song.
        if ["yes", "yeah", "yep", "ok", "okay", "sure", "thanks", "thank you", "hello", "hi"].contains(t) { return .unrelated }
        return named(t)
    }

    /// The part of an answer worth searching for: "how about something by Arijit Singh" → "arijit singh".
    private static func named(_ raw: String) -> Answer {
        var q = plain(raw)
        let lead = "^(?:(?:um+|uh+|hmm+|maybe|actually|ok|okay|yes|yeah|how about|what about|let's hear|lets hear|i want to hear|"
            + "i wanna hear|i want to listen to|i'd like to hear|i want|i'd like|give me|play|put on|listen to|some|something by|"
            + "anything by|something|a song by|songs by|a song from|songs from|another song by|the song|by)\\s+)+"
        q = q.replacingOccurrences(of: lead, with: "", options: .regularExpression)
        q = q.trimmingCharacters(in: .whitespaces)
        if ["", "music", "song", "songs", "some", "something", "anything", "one"].contains(q) { return .next }
        return .play(q)
    }

    /// Lower case, one space between words, no punctuation at the ends and none of the politeness around a request.
    private static func plain(_ s: String) -> String {
        var t = s.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "[,.!?;:]", with: " ", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        t = t.replacingOccurrences(of: "^(?:(?:hey|hi|ok|okay) kiki\\s+)", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "^(?:(?:kiki|please|can you|could you|would you|will you|i want you to|i need you to|now)\\s+)+",
                                   with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?:\\s+(?:please|for me|now|on spotify|on apple music|kiki))+$", with: "", options: .regularExpression)
        return t
    }
}
