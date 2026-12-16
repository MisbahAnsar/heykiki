import Foundation

/// Finds "Hey Kiki" in a live transcript and returns what was said after it.
public enum WakeWord {
    private static let greetings: Set<String> = ["hey", "hay", "hi", "okay", "ok", "hello", "yo", "a"]
    /// "Kiki" and the ways speech recognition tends to write it.
    private static let names: Set<String> = ["kiki", "kikki", "keke", "keki", "kikie", "kiky", "kikey", "keeky", "keeki", "kiwi", "kicky", "kirky", "kiti",
                                             "kitty", "kitten", "niki", "nikki", "kikis", "keeks", "kiks", "kik", "kiké", "kikí", "kiko"]
    /// Written as two words: "key key", "ki ki".
    private static let halves: Set<String> = ["key", "ki", "kee"]
    /// With an Indian English recogniser "Hey Kiki" often arrives as "Play Kiki" or "Play kijiye"; those only count
    /// with an unmistakable name.
    private static let strongNames: Set<String> = ["kiki", "kikki", "kikie", "kiky", "kikey", "keki", "kijiye", "kkk"]
    /// Greetings that are also ordinary words: "a kitten" and "a kiwi" are no wake phrase, "a Kiki" is a misheard "Hey Kiki".
    private static let weakGreetings: Set<String> = ["a"]
    private static func greets(_ greeting: String, _ name: String) -> Bool {
        guard greetings.contains(greeting) else { return false }
        if weakGreetings.contains(greeting) { return strongNames.contains(name) }
        return names.contains(name) || name == "kijiye"
    }
    /// "Hey" is easily lost: "Kiki, volume 20" counts when the name opens the sentence and a command follows.
    private static let commandWords: Set<String> = ["volume", "set", "turn", "play", "pause", "stop", "start", "open", "mute", "unmute", "remind", "increase", "decrease",
                                                    "lower", "raise", "next", "skip", "search", "type", "send", "timer", "resume", "full", "max", "half"]
    private static let joined: Set<String> = ["heykiki", "heykeke", "heykikki", "heykitty", "hikiki", "haikiki", "haykiki"]

    private static func tokens(_ s: String) -> [(word: String, range: Range<String.Index>)] {
        var out: [(String, Range<String.Index>)] = []
        var start: String.Index?
        var i = s.startIndex
        func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "'" || c == "’" }
        while i <= s.endIndex {
            if i < s.endIndex, isWord(s[i]) { if start == nil { start = i } }
            else if let a = start {
                out.append((s[a..<i].lowercased().filter { $0.isLetter || $0.isNumber }, a..<i)); start = nil
            }
            if i == s.endIndex { break }
            i = s.index(after: i)
        }
        return out
    }

    private static let otherAssistants: Set<String> = ["siri", "google", "alexa", "cortana", "bixby"]

    /// The wake phrase in the recogniser's other readings of a finished phrase: it sometimes ranks "Hey" or "Hey, Keith"
    /// above "Hey Kiki". Only a plain "Kiki" counts here, and never when the first reading calls another assistant.
    public static func match(otherReadings: [String], of best: String) -> String? {
        guard !tokens(best).contains(where: { otherAssistants.contains($0.word) }) else { return nil }
        for reading in otherReadings.prefix(5) {
            let t = tokens(reading)
            let named = t.indices.dropFirst().contains { greetings.contains(t[$0 - 1].word) && strongNames.contains(t[$0].word) }
            if named || t.contains(where: { joined.contains($0.word) }), let tail = match(reading) { return tail }
        }
        return nil
    }

    /// The command spoken after the *last* "hey kiki" in `transcript` ("" for just the wake phrase), exactly as heard,
    /// numbers and % signs included; nil when the phrase was not said.
    public static func match(_ transcript: String) -> String? {
        let t = tokens(transcript)
        var end: String.Index?
        var i = 0
        while i < t.count {
            if joined.contains(t[i].word) { end = t[i].range.upperBound }
            else if i + 1 < t.count, greets(t[i].word, t[i + 1].word) { end = t[i + 1].range.upperBound }
            // "Hey KG". Not after "a": "a kg of rice" is no wake phrase.
            else if i + 1 < t.count, greetings.contains(t[i].word), !weakGreetings.contains(t[i].word), t[i + 1].word == "kg" { end = t[i + 1].range.upperBound }
            else if i + 1 < t.count, t[i].word == "play", strongNames.contains(t[i + 1].word) { end = t[i + 1].range.upperBound }
            else if i + 2 < t.count, greetings.contains(t[i].word) || t[i].word == "play", halves.contains(t[i + 1].word), halves.contains(t[i + 2].word) { end = t[i + 2].range.upperBound }
            i += 1
        }
        if end == nil, t.count >= 2, strongNames.contains(t[0].word), commandWords.contains(t[1].word) { end = t[0].range.upperBound }
        // Clipped to its last syllable ("ki volume 80"): only for the volume, which nobody says that way by chance.
        if end == nil, t.count >= 2, t[0].word == "ki", ["volume", "mute", "unmute"].contains(t[1].word) { end = t[0].range.upperBound }
        guard let end else { return nil }
        var tail = Substring(transcript[end...])
        while let c = tail.first, c.isWhitespace || ",.!?;:-–—".contains(c) { tail = tail.dropFirst() }
        while let c = tail.last, c.isWhitespace || ",.!;:".contains(c) { tail = tail.dropLast() }
        return String(tail)
    }
}
