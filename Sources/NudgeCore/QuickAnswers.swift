import Foundation

/// Questions Kiki answers straight from the clock, without the model: exact, instant and never embellished.
public enum QuickAnswer {
    public enum Kind: Equatable, Sendable { case time, date, day, timeAndDate, tomorrowDate, tomorrowDay, week }

    /// Words that don't change the question ("hey Kiki, what time is it now please").
    private static let filler: Set<String> = ["hey", "hi", "ok", "okay", "kiki", "please", "now", "right", "currently", "exactly",
                                              "tell", "me", "can", "could", "would", "you", "do", "know", "so", "um", "uh", "quick", "quickly"]
    private static let phrases: [Kind: Set<String>] = [
        .time: ["what time is it", "whats the time", "what is the time", "the time", "time", "what time", "current time",
                "what time it is", "time is it", "whats the current time", "what is the current time", "time please"],
        .date: ["whats the date", "what is the date", "whats todays date", "what is todays date", "todays date", "the date",
                "what date is it", "what date is today", "date today", "whats the date today", "what is the date today", "what date",
                "what is date today", "date is today", "todays date please", "tell me the date", "tell me todays date",
                "what is todays date please", "current date", "whats the current date", "what is the current date", "date"],
        .day: ["what day is it", "what day is today", "whats today", "what is today", "which day is it", "what day", "what day is it today",
               "which day is today", "what day today", "tell me the day", "tell me what day it is"],
        .timeAndDate: ["whats the time and date", "what is the time and date", "whats the date and time", "what is the date and time",
                       "date and time", "time and date"],
        .tomorrowDate: ["tomorrows date", "what is tomorrows date", "whats tomorrows date", "what date is tomorrow", "date tomorrow"],
        .tomorrowDay: ["what day is tomorrow", "tomorrow is what day", "which day is tomorrow"],
        .week: ["what week is it", "current week number", "what week number is it", "which week is it"],
    ]

    private static let cities: [String: String] = [
        "tokyo": "Asia/Tokyo", "london": "Europe/London", "paris": "Europe/Paris", "berlin": "Europe/Berlin",
        "new york": "America/New_York", "nyc": "America/New_York", "los angeles": "America/Los_Angeles",
        "san francisco": "America/Los_Angeles", "chicago": "America/Chicago", "dubai": "Asia/Dubai",
        "singapore": "Asia/Singapore", "sydney": "Australia/Sydney", "mumbai": "Asia/Kolkata",
        "delhi": "Asia/Kolkata", "kolkata": "Asia/Kolkata", "india": "Asia/Kolkata",
        "utc": "UTC", "gmt": "GMT", "hong kong": "Asia/Hong_Kong", "seoul": "Asia/Seoul",
        "toronto": "America/Toronto", "vancouver": "America/Vancouver",
    ]

    /// Only when the whole request is one of these questions.
    public static func kind(_ utterance: String) -> Kind? {
        let words = utterance.lowercased()
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { !filler.contains($0) }
        guard !words.isEmpty, words.count <= 8 else { return nil }
        let key = words.joined(separator: " ")
        for kind in [Kind.timeAndDate, .tomorrowDate, .tomorrowDay, .week, .time, .date, .day] where phrases[kind]?.contains(key) == true { return kind }
        return looseKind(words)
    }

    /// Same questions with the words in another order ("today date what is", "date today").
    private static func looseKind(_ words: [String]) -> Kind? {
        let bag = Set(words)
        let allowed: Set<String> = ["what", "whats", "is", "the", "it", "today", "todays", "current", "date", "day", "time",
                                    "and", "which", "tell", "give"]
        guard bag.isSubset(of: allowed) else { return nil }
        let date = bag.contains("date")
        let day = bag.contains("day")
        let time = bag.contains("time")
        if date && time { return .timeAndDate }
        if date { return .date }
        if day && !time { return .day }
        if time && !date && !day { return .time }
        return nil
    }

    public static func timeInZone(_ utterance: String) -> (label: String, zone: TimeZone)? {
        let q = utterance.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: #"[?!.,]+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(please |can you |could you |tell me |what(?:'s| is) |whats )+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"^(?:what(?:'s| is) the |whats the )?time in ([a-z][a-z\s]{1,30})$"#,
            #"^what time is it in ([a-z][a-z\s]{1,30})$"#,
            #"^([a-z][a-z\s]{1,30}) time$"#,
            #"^time in ([a-z][a-z\s]{1,30})$"#,
        ]
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
                  let r = Range(m.range(at: 1), in: q) else { continue }
            let city = String(q[r]).trimmingCharacters(in: .whitespaces)
            if let id = cities[city], let zone = TimeZone(identifier: id) { return (city, zone) }
            if let zone = TimeZone(identifier: city) { return (city, zone) }
        }
        return nil
    }

    public static func answer(_ utterance: String, now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String? {
        if let place = timeInZone(utterance) {
            let f = DateFormatter()
            f.locale = locale
            f.timeZone = place.zone
            f.setLocalizedDateFormatFromTemplate("jmm")
            return "It's \(f.string(from: now)) in \(place.label.capitalized)."
        }
        guard let k = kind(utterance) else { return nil }
        func format(_ template: String, date: Date = now) -> String {
            let f = DateFormatter()
            f.locale = locale; f.timeZone = timeZone
            f.setLocalizedDateFormatFromTemplate(template)
            return f.string(from: date)
        }
        let time = format("jmm"), date = format("EEEEdMMMMy"), day = format("EEEE")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        switch k {
        case .time: return "It's \(time)."
        case .date: return "It's \(date)."
        case .day: return "It's \(day)."
        case .timeAndDate: return "It's \(time) on \(date)."
        case .tomorrowDate: return "Tomorrow is \(format("EEEEdMMMMy", date: tomorrow))."
        case .tomorrowDay: return "Tomorrow is \(format("EEEE", date: tomorrow))."
        case .week:
            let week = calendar.component(.weekOfYear, from: now)
            return "It's week \(week)."
        }
    }
}
