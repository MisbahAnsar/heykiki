import Foundation

/// Understands how people say a volume: "volume 100%", "volume twenty percent", "20% volume", "full volume",
/// "turn the volume up to eighty", "half volume", "mute".
public enum VolumePhrases {
    public enum Request: Equatable, Sendable { case set(Int), mute, unmute }

    private static let units = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                                "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
                                "seventeen": 17, "eighteen": 18, "nineteen": 19]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fourty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]

    /// "twenty five percent" → "25 percent", "a hundred" / "one hundred" → "100".
    public static func digits(_ text: String) -> String {
        let words = text.lowercased().replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init)
        var out: [String] = []
        var i = 0
        func bare(_ w: String) -> (String, String) {   // "five," → ("five", ",")
            let core = w.trimmingCharacters(in: .punctuationCharacters)
            guard !core.isEmpty, let r = w.range(of: core) else { return (w, "") }
            return (core, String(w[r.upperBound...]))
        }
        while i < words.count {
            let (w, tail) = bare(words[i])
            if w == "hundred" { out.append("100" + tail); i += 1 }
            else if (w == "a" || w == "one"), i + 1 < words.count, bare(words[i + 1]).0 == "hundred" { out.append("100" + bare(words[i + 1]).1); i += 2 }
            else if let t = tens[w] {
                if tail.isEmpty, i + 1 < words.count, let u = units[bare(words[i + 1]).0], (1...9).contains(u) { out.append(String(t + u) + bare(words[i + 1]).1); i += 2 }
                else { out.append(String(t) + tail); i += 1 }
            } else if let u = units[w] { out.append(String(u) + tail); i += 1 }
            else { out.append(words[i]); i += 1 }
        }
        return out.joined(separator: " ")
    }

    private static func rx(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    /// nil when the sentence isn't about setting the volume to something definite.
    public static func parse(_ text: String) -> Request? {
        // "volume" misheard, when the whole sentence is just that word and a percentage ("Bollywood 20%").
        if let m = rx("^\\s*(?:bollywood|valium|volum|bolume|vol|ballroom|column|wallium) (\\d{1,3})\\s*(?:%|percent|per cent)[.!]?\\s*$", digits(text)), let n = Int(m[1]) { return .set(min(100, n)) }
        guard rx("\\b(?:volume|sound|mute|unmute|audio)\\b", text) != nil else { return nil }
        let t = digits(text)
        if rx("\\bunmute\\b", t) != nil { return .unmute }
        if rx("\\bmute\\b(?: (?:my|the))?(?: (?:mac|computer|sound|volume|audio|speakers?))?[.!]?$", t) != nil
            || rx("\\bsilence\\b(?: (?:my|the))? (?:mac|computer|sound|volume)\\b", t) != nil { return .mute }
        let name = "(?:volume|sound)"
        let number = "(\\d{1,3})"
        // "volume 20", "volume to 100%", "set the volume level at 40 percent", "turn the volume up to 80"
        if let m = rx("\\b\(name)(?: level)?(?: (?:up|down))?(?: (?:to|at|is|of))?(?: (?:be|like|about))? \(number)\\s*(?:%|percent|per cent)?(?!\\d)", t), let n = Int(m[1]) { return .set(min(100, n)) }
        // "20% volume", "set it to 50 percent volume"
        if let m = rx("\\b\(number)\\s*(?:%|percent|per cent)(?: of)?(?: the)?(?: of the)? \(name)\\b", t), let n = Int(m[1]) { return .set(min(100, n)) }
        // "increase the volume to 60", with other words between
        if let m = rx("\\b\(name)\\b[a-z ]{0,20}?\\bto \(number)\\s*(?:%|percent|per cent)?(?!\\d)", t), let n = Int(m[1]) { return .set(min(100, n)) }
        if rx("\\b(?:full|max|maximum) \(name)\\b|\\b\(name)(?: to)?(?: the)? (?:full|max|maximum)\\b", t) != nil { return .set(100) }
        if rx("\\bhalf \(name)\\b|\\b\(name)(?: to)? half\\b", t) != nil { return .set(50) }
        return nil
    }
}
