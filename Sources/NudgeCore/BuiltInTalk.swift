import Foundation

/// Day-to-day lines Kiki answers herself, instantly, without a model. Word order can vary
/// ("Kiki good morning", "morning good Kiki"): matching uses the words that remain after her name
/// and polite filler are dropped. Anything with extra topic words is left for the usual path.
public enum BuiltInTalk {
    public enum Reply: Equatable, Sendable {
        /// A short line to show, and to speak when the request was spoken or speaking is on.
        case say(String)
        /// Stop talking, close this listen, and wait for "Hey Kiki" again.
        case hush
        /// Morning brief or evening recap, composed from this Mac.
        case brief(BriefKind)
    }

    /// Words that never change a built-in line.
    private static let filler: Set<String> = [
        "hey", "hiya", "ok", "okay", "kiki", "please", "pls", "can", "could", "would", "will",
        "you", "me", "my", "the", "a", "an", "to", "for", "just", "so", "um", "uh", "now",
        "there", "again", "quickly", "quick",
    ]

    private static let jokes = [
        "Why did the scarecrow win an award? He was outstanding in his field.",
        "Why don't scientists trust atoms? Because they make up everything.",
        "What do you call a fake noodle? An impasta.",
        "Why did the bicycle fall over? It was two tired.",
        "What do you call a bear with no teeth? A gummy bear.",
        "Why can't a nose be twelve inches long? Because then it would be a foot.",
        "What did one wall say to the other? I'll meet you at the corner.",
        "Why did the math book look sad? It had too many problems.",
    ]

    /// The built-in reply, or nil when this is not one of these lines.
    public static func reply(for utterance: String, now: Date = Date(), calendar: Calendar = .current) -> Reply? {
        let words = tokens(utterance)
        guard !words.isEmpty, words.count <= 14 else { return nil }
        let bag = Set(words)
        let key = words.joined(separator: " ")

        if isHush(bag, key: key) { return .hush }
        if isMorningBrief(bag) { return .brief(.morning) }
        if isRecap(bag, key: key) { return .brief(.recap) }

        if let line = greeting(bag, now: now, calendar: calendar) { return .say(line) }
        if isHowAreYou(bag) { return .say("I'm good. What do you need?") }
        if isThanks(bag) { return .say("You're welcome.") }
        if isApology(bag) { return .say("No worries.") }
        if isBye(bag) { return .say(byeLine(now: now, calendar: calendar)) }
        if isPraise(bag) { return .say("Thank you.") }
        if isJoke(bag, key: key) { return .say(joke(now: now, calendar: calendar)) }
        if let line = feeling(bag) { return .say(line) }
        if isHere(bag) { return .say("I'm here.") }
        if isHelp(bag, key: key) {
            return .say("Hold Control and Space, then ask. I can tell the time, give your morning brief, pause music, set a timer, or answer a question.")
        }
        return nil
    }

    public static func isHush(_ utterance: String) -> Bool {
        if case .hush = reply(for: utterance) { return true }
        return false
    }

    // MARK: - Matching

    static func tokens(_ utterance: String) -> [String] {
        utterance.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "'", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    private static func isHush(_ bag: Set<String>, key: String) -> Bool {
        if bag.contains("music") || bag.contains("song") || bag.contains("timer") || bag.contains("spotify") { return false }
        if bag.isSuperset(of: ["shut", "up"]) { return bag.subtracting(["shut", "up", "kiki", "please", "now", "hey"]).isEmpty }
        let hushKeys: Set<String> = [
            "be quiet", "stop talking", "stop speaking", "stop saying", "hush", "shush", "zip it",
            "silence", "quiet please", "please be quiet", "thats enough", "that is enough",
            "enough talking", "dont talk", "do not talk", "stop it kiki",
        ]
        if hushKeys.contains(key) { return true }
        let core = bag.subtracting(["hey", "ok", "okay", "kiki", "please", "pls", "now"])
        if core == ["quiet"] || core == ["hush"] || core == ["shush"] || core == ["silence"] { return true }
        if core == ["stop", "talking"] || core == ["stop", "speaking"] || core == ["be", "quiet"] { return true }
        return false
    }

    private static func isMorningBrief(_ bag: Set<String>) -> Bool {
        let core = bag.subtracting(filler).subtracting(["give", "get", "tell", "what", "whats", "is", "my", "me", "today", "this"])
        if core == ["brief"] || core == ["morning", "brief"] || core == ["daily", "brief"] { return true }
        if core == ["brief", "me"] { return true }
        if bag.contains("brief"), bag.contains("morning") { return core.subtracting(["morning", "brief"]).isEmpty }
        return false
    }

    private static func isRecap(_ bag: Set<String>, key: String) -> Bool {
        if key.contains("recap") && bag.subtracting(filler).subtracting(["recap", "day", "daily", "my", "me", "give"]).isEmpty { return true }
        return false
    }

    private static func greeting(_ bag: Set<String>, now: Date, calendar: Calendar) -> String? {
        let core = bag.subtracting(["hey", "hi", "hello", "yo", "hiya", "howdy", "kiki", "there", "good", "please"])
        let hour = calendar.component(.hour, from: now)
        if bag.contains("gm"), bag.subtracting(["gm", "kiki", "hey", "please"]).isEmpty {
            return "Good morning. What do you need?"
        }
        if bag.contains("morning"), core.subtracting(["morning"]).isEmpty, bag.subtracting(["good", "morning", "hey", "hi", "hello", "kiki", "there", "please"]).isEmpty {
            return "Good morning. What do you need?"
        }
        if bag.contains("afternoon"), bag.subtracting(["good", "afternoon", "hey", "hi", "hello", "kiki", "there", "please"]).isEmpty {
            return "Good afternoon. What do you need?"
        }
        if bag.contains("evening"), bag.subtracting(["good", "evening", "hey", "hi", "hello", "kiki", "there", "please"]).isEmpty {
            return "Good evening. What do you need?"
        }
        if bag.contains("gn"), bag.subtracting(["gn", "kiki", "hey", "please"]).isEmpty {
            return "Good night."
        }
        if (bag.contains("night") || bag.contains("goodnight")),
           bag.subtracting(["good", "night", "goodnight", "hey", "hi", "hello", "kiki", "there", "please", "nighty"]).isEmpty {
            return "Good night."
        }
        let hello: Set<String> = ["hi", "hello", "hey", "yo", "hiya", "howdy"]
        if !bag.isDisjoint(with: hello), bag.subtracting(hello).subtracting(["kiki", "there", "please", "hey"]).isEmpty {
            return KikiPersona.greeting(hour: hour) + ". What do you need?"
        }
        return nil
    }

    private static func isHowAreYou(_ bag: Set<String>) -> Bool {
        let chat: Set<String> = filler.union(["hi", "hello", "yo", "what", "whats", "up", "how", "are", "you", "doing", "going",
                                               "today", "tonight", "it", "is", "hows", "things", "and"])
        guard bag.isSubset(of: chat) else { return false }
        if bag.contains("how"), bag.contains("are") { return true }
        if bag.contains("how"), bag.contains("going") || bag.contains("things") { return true }
        if (bag.contains("whats") || bag.contains("what")), bag.contains("up") { return true }
        return false
    }

    private static func isThanks(_ bag: Set<String>) -> Bool {
        let thanks: Set<String> = ["thanks", "thank", "thankyou", "thx", "ty", "cheers", "appreciate"]
        guard !bag.isDisjoint(with: thanks) else { return false }
        return bag.subtracting(thanks).subtracting(filler).subtracting(["thank", "you", "so", "much", "very", "lot", "that", "help", "helping"]).isEmpty
    }

    private static func isBye(_ bag: Set<String>) -> Bool {
        let bye: Set<String> = ["bye", "goodbye", "later", "ya"]
        if bag.contains("bye") || bag.contains("goodbye") {
            return bag.subtracting(bye).subtracting(filler).subtracting(["good", "see", "talk"]).isEmpty
        }
        if bag.contains("see"), bag.contains("you") || bag.contains("ya") {
            return bag.subtracting(["see", "you", "ya", "later", "soon", "tomorrow"]).subtracting(filler).isEmpty
        }
        return false
    }

    private static func byeLine(now: Date, calendar: Calendar) -> String {
        calendar.component(.hour, from: now) >= 21 ? "Good night." : "See you later."
    }

    private static func isApology(_ bag: Set<String>) -> Bool {
        let sorry: Set<String> = ["sorry", "apologies", "apology"]
        if !bag.isDisjoint(with: sorry) {
            return bag.subtracting(sorry).subtracting(filler).subtracting(["i", "am", "im", "so", "really"]).isEmpty
        }
        return bag == ["my", "bad"] || bag.subtracting(filler) == ["my", "bad"]
    }

    private static func isPraise(_ bag: Set<String>) -> Bool {
        // "I love you" is handled by KikiBoundaries, with an approved line and no reciprocation.
        if (bag.contains("love") || bag.contains("like") || bag.contains("adore")), bag.contains("you") { return false }
        let praise: Set<String> = ["awesome", "amazing", "perfect", "great", "nice", "cool", "brilliant", "lovely", "best"]
        guard !bag.isDisjoint(with: praise) else { return false }
        return bag.subtracting(praise).subtracting(filler).subtracting(["you", "are", "youre", "job", "work", "one", "well", "done", "thats", "that", "is", "was"]).isEmpty
    }

    private static func isJoke(_ bag: Set<String>, key: String) -> Bool {
        if bag.contains("joke") || key.contains("make me laugh") || key.contains("make me smile") {
            return bag.subtracting(filler).subtracting(["tell", "say", "joke", "jokes", "funny", "another", "make", "laugh", "smile", "something"]).isEmpty
        }
        return false
    }

    private static func joke(now: Date, calendar: Calendar) -> String {
        let day = calendar.ordinality(of: .day, in: .year, for: now) ?? 1
        return jokes[day % jokes.count]
    }

    private static func feeling(_ bag: Set<String>) -> String? {
        let moods: [(Set<String>, String)] = [
            (["tired", "sleepy"], "Rest if you can. I can set a short timer if that helps."),
            (["bored"], "Want a timer, some music, or your morning brief?"),
            (["happy"], "Good. What do you need?"),
            (["sad"], "I'm here. Tell me what you need."),
            (["stressed"], "One thing at a time. What should we do first?"),
            (["fine", "good", "okay", "ok"], "Good. What do you need?"),
        ]
        guard bag.contains("i") || bag.contains("im") || bag.contains("i'm") || bag.contains("am") else { return nil }
        for (words, line) in moods where !bag.isDisjoint(with: words) {
            if bag.subtracting(words).subtracting(["i", "im", "am", "so", "really", "very", "bit", "little", "today", "tonight", "feeling"]).subtracting(filler).isEmpty {
                return line
            }
        }
        return nil
    }

    private static func isHere(_ bag: Set<String>) -> Bool {
        bag.contains("there") || bag.contains("awake")
            ? bag.subtracting(["are", "you", "there", "awake", "kiki", "hey"]).subtracting(filler).isEmpty
            : false
    }

    private static func isHelp(_ bag: Set<String>, key: String) -> Bool {
        if key == "help" || key == "help me" || key == "what can i say" || key == "show commands" { return true }
        if bag.contains("help"), bag.subtracting(["help", "me", "please", "kiki", "hey", "can", "you"]).isEmpty { return true }
        return false
    }

    /// Every fixed line these commands can say, so her voice can keep them ready.
    public static var spokenLines: [String] {
        [
            "Thank you.",
            "You're welcome.",
            "No worries.",
            "I'm good. What do you need?",
            "I'm here.",
            "Good morning. What do you need?",
            "Good afternoon. What do you need?",
            "Good evening. What do you need?",
            "Hey, still up. What do you need?",
            "Good night.",
            "See you later.",
            "Rest if you can. I can set a short timer if that helps.",
            "Want a timer, some music, or your morning brief?",
            "Good. What do you need?",
            "I'm here. Tell me what you need.",
            "One thing at a time. What should we do first?",
            "Hold Control and Space, then ask. I can tell the time, give your morning brief, pause music, set a timer, or answer a question.",
        ] + jokes
    }
}

/// The line Kiki can already say for this request, before any model runs.
public enum InstantReply {
    public static func spokenLine(for utterance: String, now: Date = Date(), calendar: Calendar = .current) -> String? {
        if BuiltInTalk.isHush(utterance) { return nil }
        if let line = QuickAnswer.answer(utterance, now: now) { return line }
        if case .say(let line) = KikiBoundaries.outcome(for: utterance) { return line }
        if case .say(let line) = BuiltInTalk.reply(for: utterance, now: now, calendar: calendar) { return line }
        if let line = LocalCalc.answer(utterance) { return line }
        return KikiIdentity.answer(for: utterance)
    }
}
