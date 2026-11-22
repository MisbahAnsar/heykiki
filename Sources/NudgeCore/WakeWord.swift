import Foundation

/// Finds "Hey Kiki" in a live transcript and returns what was said after it.
public enum WakeWord {
    private static let greetings: Set<String> = ["hey", "hay", "hi", "okay", "ok", "hello", "yo", "a"]
    private static let names: Set<String> = ["kiki", "kikki", "keke", "keki", "kikki", "kikie", "kiky", "kikey", "keeky", "kiwi", "kikí", "kicky", "kirky", "kiti"]

    private static func words(_ s: String) -> [String] {
        s.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    /// The command spoken after the *last* "hey kiki" in `transcript` ("" for just the wake phrase);
    /// nil when the phrase was not said.
    public static func match(_ transcript: String) -> String? {
        let w = words(transcript)
        var found: Int? = nil
        var i = 0
        while i < w.count {
            if w[i] == "heykiki" || w[i] == "heykeke" { found = i + 1 }
            else if i + 1 < w.count, greetings.contains(w[i]), names.contains(w[i + 1]) { found = i + 2 }
            i += 1
        }
        guard let end = found else { return nil }
        return w[end...].joined(separator: " ")
    }
}
