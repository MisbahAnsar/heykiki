import Foundation

/// Fixed answers to "who made you?" and friends. The on-device model doesn't know who made Kiki (it guessed Apple),
/// so these are answered directly, the same way every time.
public enum KikiIdentity {
    public static let creator = "Misbah Ansari"

    private static func has(_ u: String, _ words: [String]) -> Bool { words.contains { u.contains($0) } }

    /// What Kiki says, or nil when the question isn't about Kiki herself.
    public static func answer(for question: String) -> String? {
        var u = question.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey|hi|hello|ok|okay)[, ]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(kiki|hey kiki)[, ]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!,\"“”"))
        u = u.replacingOccurrences(of: #"^(please |can you |could you |tell me )+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!,\"“”"))
        guard !u.isEmpty, u.count <= 120 else { return nil }
        let about = u.contains("you") || u.contains("kiki") || u.contains("heykiki") || u.contains("hey kiki")

        // "are you made by Apple / OpenAI / Google …", "are you siri / chatgpt …"
        let companies = ["apple", "openai", "open ai", "google", "anthropic", "microsoft", "meta", "amazon", "chatgpt", "chat gpt", "gemini", "siri", "alexa"]
        if about, has(u, ["made by", "created by", "built by", "developed by", "from apple", "from google", "from openai", "owned by", "by apple", "by openai", "by google", "by anthropic", "by microsoft"])
            || (u.hasPrefix("are you ") && has(u, companies)) || (u.hasPrefix("is kiki ") && has(u, companies)) {
            if has(u, companies) {
                return "No, I'm Kiki, and \(creator) made me. I use a language model to think, Apple's on-device one by default, but I'm not a product of Apple or any big company."
            }
        }

        let makerWords = ["who made", "who created", "who built", "who developed", "who designed", "who programmed", "who coded", "who wrote you", "who invented",
                          "who's your creator", "who is your creator", "who's your developer", "who is your developer", "who's your maker", "who is your maker",
                          "who's your owner", "who is your owner", "who owns you", "who's behind", "who is behind", "who are your creators", "who is the creator", "who's the creator",
                          "who is the developer", "who's the developer", "who's your dad", "who is your dad", "who's your father", "who is your father", "which company made",
                          "what company made", "which company built", "who trained you", "where did you come from", "where do you come from", "who gave you life", "your creator", "your developer", "your maker"]
        if about, has(u, makerWords) {
            return "I was made by \(creator), an independent developer. I'm part of HeyKiki, and I live in your Mac's notch."
        }

        let whoAreYou = ["who are you", "who you are", "what are you", "tell me about yourself", "introduce yourself", "what is kiki", "who is kiki", "what's kiki", "who's kiki",
                         "what is heykiki", "what's heykiki", "what can you do", "what do you do"]
        if whoAreYou.contains(u) || (u.hasPrefix("who are you") && u.count < 40) {
            if u.contains("what can you do") || u.contains("what do you do") {
                return "I live in your notch and do things when you ask: pause and play music, open apps and websites, set timers and reminders, rewrite your text, and run rules like “when my battery hits thirty percent, tell me”. \(creator) built me."
            }
            return "I'm Kiki, a little ghost who lives in your Mac's notch. \(creator) built me. Hold control and space and tell me what you need."
        }
        return nil
    }
}
