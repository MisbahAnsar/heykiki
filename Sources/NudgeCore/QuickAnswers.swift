import Foundation

/// Questions Kiki answers straight from the clock, without the model: exact, instant and never embellished.
public enum QuickAnswer {
    public enum Kind: Equatable, Sendable { case time, date, day, timeAndDate }

    /// Words that don't change the question ("hey Kiki, what time is it now please").
    private static let filler: Set<String> = ["hey", "hi", "ok", "okay", "kiki", "please", "now", "right", "currently", "exactly",
                                              "tell", "me", "can", "could", "would", "you", "do", "know", "so", "um", "uh", "quick", "quickly"]
    private static let phrases: [Kind: Set<String>] = [
        .time: ["what time is it", "whats the time", "what is the time", "the time", "time", "what time", "current time",
                "what time it is", "time is it", "whats the current time", "what is the current time"],
        .date: ["whats the date", "what is the date", "whats todays date", "what is todays date", "todays date", "the date",
                "what date is it", "what date is today", "date today", "whats the date today", "what is the date today", "what date"],
        .day: ["what day is it", "what day is today", "whats today", "what is today", "which day is it", "what day", "what day is it today"],
        .timeAndDate: ["whats the time and date", "what is the time and date", "whats the date and time", "what is the date and time",
                       "date and time", "time and date"],
    ]

    /// Only when the whole request is one of these questions ("what time is it in Tokyo" goes to the model).
    public static func kind(_ utterance: String) -> Kind? {
        let words = utterance.lowercased()
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { !filler.contains($0) }
        guard !words.isEmpty, words.count <= 8 else { return nil }
        let key = words.joined(separator: " ")
        for kind in [Kind.timeAndDate, .time, .date, .day] where phrases[kind]?.contains(key) == true { return kind }
        return nil
    }

    public static func answer(_ utterance: String, now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String? {
        guard let k = kind(utterance) else { return nil }
        func format(_ template: String) -> String {
            let f = DateFormatter()
            f.locale = locale; f.timeZone = timeZone
            f.setLocalizedDateFormatFromTemplate(template)
            return f.string(from: now)
        }
        let time = format("jmm"), date = format("EEEEdMMMMy"), day = format("EEEE")
        switch k {
        case .time: return "It's \(time)."
        case .date: return "It's \(date)."
        case .day: return "It's \(day)."
        case .timeAndDate: return "It's \(time) on \(date)."
        }
    }
}
