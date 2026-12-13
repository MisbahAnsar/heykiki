import Foundation

// MARK: - "Show me options": Kiki lists a few places to look, and opens only the one you pick

public struct KikiChoice: Equatable, Sendable {
    public var name: String
    /// "YouTube", "Reddit", "GitHub", "Google" or the site's own address.
    public var source: String
    public var url: String
    public init(name: String, source: String, url: String) { self.name = name; self.source = source; self.url = url }
}

public enum KikiChoices {
    public static let limit = 4
    public static let lifetime: TimeInterval = 5 * 60

    /// Well-known resources open directly. Everything else is a search, built here: an address from the model is
    /// never opened.
    private static let known: [(key: String, name: String, url: String)] = [
        ("the odin project", "The Odin Project", "https://www.theodinproject.com"),
        ("odin project", "The Odin Project", "https://www.theodinproject.com"),
        ("freecodecamp", "freeCodeCamp", "https://www.freecodecamp.org/learn"),
        ("free code camp", "freeCodeCamp", "https://www.freecodecamp.org/learn"),
        ("full stack open", "Full Stack Open", "https://fullstackopen.com/en/"),
        ("roadmap.sh", "roadmap.sh", "https://roadmap.sh"),
        ("mdn", "MDN Web Docs", "https://developer.mozilla.org"),
        ("rustlings", "Rustlings", "https://rustlings.rust-lang.org"),
        ("rust book", "The Rust Book", "https://doc.rust-lang.org/book/"),
        ("rust programming language book", "The Rust Book", "https://doc.rust-lang.org/book/"),
        ("cs50", "CS50", "https://cs50.harvard.edu/x/"),
        ("khan academy", "Khan Academy", "https://www.khanacademy.org"),
        ("kaggle", "Kaggle Learn", "https://www.kaggle.com/learn"),
        ("neetcode", "NeetCode", "https://neetcode.io"),
        ("system design primer", "System Design Primer", "https://github.com/donnemartin/system-design-primer"),
        ("python tutorial", "Official Python tutorial", "https://docs.python.org/3/tutorial/"),
        ("duolingo", "Duolingo", "https://www.duolingo.com"),
    ]

    private static func tidy(_ s: String, max: Int) -> String {
        var t = s.replacingOccurrences(of: "[*`\\[\\]]|^#+\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'.,;:-"))
        if t.count > max { t = String(t.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…" }
        return t
    }

    private static func encoded(_ q: String) -> String? {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return q.addingPercentEncoding(withAllowedCharacters: allowed)
    }

    /// One row from a name, where to look and what to search for. Nil when there is nothing to look up.
    public static func make(name: String, place: String, search: String) -> KikiChoice? {
        // The place is shown beside the name already: "Docker tutorial (YouTube)" needn't say it twice.
        let title = tidy(name.replacingOccurrences(of: "\\s*\\((?:youtube|reddit|github)\\)|,\\s*(?:youtube|reddit|github)(?=\\))", with: "", options: [.regularExpression, .caseInsensitive]), max: 60)
        let query = tidy(search.isEmpty ? name : search, max: 120)
        guard !title.isEmpty, !query.isEmpty, let q = encoded(query) else { return nil }
        switch place.lowercased() {
        case "youtube": return KikiChoice(name: title, source: "YouTube", url: "https://www.youtube.com/results?search_query=" + q)
        case "reddit": return KikiChoice(name: title, source: "Reddit", url: "https://www.reddit.com/search/?q=" + q)
        case "github":
            if let k = knownSite(title, query), k.url.contains("github.com") { return KikiChoice(name: title, source: "GitHub", url: k.url) }
            return KikiChoice(name: title, source: "GitHub", url: "https://github.com/search?type=repositories&q=" + q)
        default:
            if let k = knownSite(title, query) {
                let host = URL(string: k.url)?.host?.replacingOccurrences(of: "www.", with: "") ?? "Website"
                return KikiChoice(name: title, source: host, url: k.url)
            }
            return KikiChoice(name: title, source: "Google", url: "https://www.google.com/search?q=" + q)
        }
    }

    private static func knownSite(_ name: String, _ search: String) -> (key: String, name: String, url: String)? {
        let n = name.lowercased()
        // Only the resource itself: "Khan Academy: Black Holes" is a page to search for, not Khan Academy's front door.
        let generic: Set<String> = ["the", "a", "official", "curriculum", "course", "courses", "website", "site", "web", "docs", "learn", "exercises", "tutorial", "roadmap", "online", "org", "com"]
        return known.first { k in
            guard n.contains(k.key) else { return false }
            return n.replacingOccurrences(of: k.key, with: " ").split { !$0.isLetter && !$0.isNumber }.allSatisfy { generic.contains(String($0)) }
        }
    }

    /// Options built on this Mac, for when the cloud isn't there (or doesn't offer any).
    public static func fallback(_ ask: ResourceAsk) -> [KikiChoice] {
        let t = ask.topic
        let l = " " + t.lowercased() + " "
        func has(_ w: [String]) -> Bool { w.contains { l.contains($0) } }
        var out: [KikiChoice] = []
        func add(_ name: String, _ place: String, _ search: String) {
            if out.count < limit, let c = make(name: name, place: place, search: search), !out.contains(where: { $0.url == c.url }) { out.append(c) }
        }
        let Topic = t.capitalizedFirst
        switch ask.prefer {
        case "youtube":
            add(Topic, "youtube", t)
            add("\(Topic) for beginners", "youtube", "\(t) for beginners")
            add("\(Topic) full course", "youtube", "\(t) full course")
            add("What people recommend", "reddit", "best \(t) videos")
        case "reddit":
            add("\(Topic) posts", "reddit", t)
            add("Best of \(t)", "reddit", "best \(t)")
            add("\(Topic) advice", "reddit", "\(t) advice")
            add("\(Topic) videos", "youtube", t)
        default:
            if ask.learning {
                if has(["full stack", "fullstack", "web dev", "web development", "front end", "frontend", "back end", "backend", "javascript", "react", "html", "css"]) {
                    add("The Odin Project", "web", "The Odin Project")
                    add("freeCodeCamp", "web", "freeCodeCamp")
                } else if has([" python "]) {
                    add("Official Python tutorial", "web", "python tutorial")
                } else if has([" rust "]) {
                    add("The Rust Book", "web", "rust book")
                    add("Rustlings exercises", "web", "rustlings")
                } else if has(["dsa", "data structure", "algorithm", "leetcode"]) {
                    add("NeetCode", "web", "neetcode")
                } else if has(["system design"]) {
                    add("System Design Primer", "github", "system design primer")
                }
                add("\(Topic) full course", "youtube", "\(t) full course")
                add("What people recommend", "reddit", "best resources to learn \(t)")
                add("\(Topic) roadmap", "web", "\(t) learning roadmap")
            } else {
                add("\(Topic) videos", "youtube", t)
                add("What people say", "reddit", t)
                add("\(Topic) on the web", "web", t)
            }
        }
        return out
    }

    /// The card's line above the list.
    public static func intro(_ topic: String) -> String {
        topic.isEmpty ? "Here are a few options. Which one should I open?" : "Here are a few options for \(topic). Which one should I open?"
    }

    /// The whole list, said aloud. Ends with the question, so she keeps listening for the answer.
    public static func spoken(_ choices: [KikiChoice]) -> String {
        let numbers = ["One", "Two", "Three", "Four", "Five", "Six"]
        let items = zip(numbers, choices).map { n, c -> String in
            let sourced = ["YouTube", "Reddit", "GitHub"].contains(c.source) && !c.name.contains(c.source)
            return "\(n), \(c.name)\(sourced ? " on \(c.source)" : "")."
        }
        return (["Here are a few options."] + items + ["Which one should I open?"]).joined(separator: " ")
    }
}

// MARK: - "I want to see something about …", "where can I learn …"

public struct ResourceAsk: Equatable, Sendable {
    public var topic: String
    /// "youtube", "reddit" or nil for a mix.
    public var prefer: String?
    public var learning: Bool
    public init(topic: String, prefer: String? = nil, learning: Bool = true) { self.topic = topic; self.prefer = prefer; self.learning = learning }

    private static let things = "options|resources|course|courses|tutorial|tutorials|videos|video|youtube videos|youtube channels|channels|reddit posts|reddit threads|posts|threads|articles|blogs|books|playlists|podcasts|websites|sites|material|materials|something to (?:read|watch)|things to (?:read|watch)"
    private static let want = "(?:i |i'm |i am |i'd )?(?:want|wanna|would like|like|need|am trying|'m trying|trying)(?: to)?"
    private static let quality = "(?:(?:a|an|some|a few|a couple of|the)? ?(?:list of )?(?:(?:good|great|free|best|nice|top) )*)"

    private static var patterns: [String] {
        [
            "^\(want) (?:see|watch|check out|explore|find|read|look at|know about) (?:something|some stuff|stuff|some things|anything|content|some content|\(things))(?: (?:about|on|for|related to|regarding|of|to learn))+ (.+)$",
            "^\(want) (?:learn|study|get into|get started with|get started in|pick up|understand how to)(?: about| how to)? (.+)$",
            "^help me (?:to )?(?:learn|study|get better at|prepare for|get into) (.+)$",
            "^(?:show|give|find|suggest|recommend|list|get|share|send)(?: me| us)? \(quality)(?:\(things)) (?:for|about|on|to learn|to|related to|in|regarding) (.+)$",
            "^(?:show|give|find|suggest|recommend)(?: me| us)? \(quality)(.+?) (?:course|courses|tutorial|tutorials|videos|resources|books|channels|playlists)$",
            "^\(want) \(quality)(?:\(things)) (?:for|about|on|to learn|related to) (.+)$",
            "^(?:i'm |i am )?looking for \(quality)(?:\(things)) (?:for|about|on|to learn|related to) (.+)$",
            "^(?:i'm |i am )?looking for \(quality)(.+?) (?:course|courses|tutorial|tutorials|videos|resources|books|channels)$",
            "^(?:are there |is there |got |do you know |do you have )?(?:any |some )(?:(?:good|great|free|nice) )*(?:\(things)) (?:for|about|on|to learn) (.+)$",
            "^where (?:can|do|should) i (?:learn|study|start learning|start with|get started with)(?: about)? (.+)$",
            "^how (?:do|can|should) (?:i|one) (?:become (?=an? )|learn |get started (?:with |in )|start learning |get into )(.+)$",
            "^what should i (?:read|watch|study) (?:to learn|about|on|for) (.+)$",
            "^(?:what are |any |know any )?(?:some )?(?:(?:good|great|nice|best) )?(?:places|somewhere|sites|websites|resources|books|channels) (?:to (?:read up|read|learn|study|watch))(?: (?:on|about))? (.+)$",
        ]
    }

    public static func parse(_ utterance: String) -> ResourceAsk? {
        var u = utterance.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        while let r = u.range(of: "^(?:hey,? kiki|kiki|hey|so|okay|ok|um|uh|please|can you|could you|would you|will you|i want you to|just|also|and)\\b[,:]?\\s+", options: .regularExpression) { u.removeSubrange(r) }
        u = u.replacingOccurrences(of: "[,]?\\s+(?:please|for me)$", with: "", options: .regularExpression)
        u = u.replacingOccurrences(of: ",\\s*(?:where|how) (?:do|should|can) i (?:start|begin).*$", with: "", options: .regularExpression)
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: u, range: NSRange(u.startIndex..., in: u)),
                  let r = Range(m.range(at: 1), in: u) else { continue }
            var topic = String(u[r])
            var prefer: String?
            if u.contains("reddit") { prefer = "reddit" }
            else if u.range(of: "\\b(youtube|video|videos|watch|channel|channels)\\b", options: .regularExpression) != nil { prefer = "youtube" }
            let learning = u.range(of: "\\b(read|learn|learning|study|course|courses|tutorial|tutorials|become|resources|books?|get into|get started|prepare|dsa)\\b", options: .regularExpression) != nil
            for p in ["\\s+(?:on|from|in) (?:youtube|reddit|google|the web|the internet)$", "^(?:learning|studying|to learn|how to learn|becoming) ", "^(?:a|an|the) ", "\\s+(?:course|courses|tutorial|tutorials|videos|resources)$", "\\s+(?:please|online)$"] {
                topic = topic.replacingOccurrences(of: p, with: "", options: .regularExpression)
            }
            topic = topic.trimmingCharacters(in: CharacterSet(charactersIn: " ,.?!\"'"))
            // "this", "my …": about your own things, not something to look up.
            if topic.range(of: "\\b(this|that|these|those|my|mine|screen|clipboard|folder|selection|it)\\b", options: .regularExpression) != nil { return nil }
            guard topic.count >= 2, topic.count <= 70 else { return nil }
            return ResourceAsk(topic: topic, prefer: prefer, learning: learning)
        }
        return nil
    }
}

// MARK: - "Open the second one", "the YouTube one"

public enum ChoicePick: Equatable, Sendable {
    case open(Int, browser: String?)
    case all
    case cancel

    private static let ordinals: [String: Int] = ["first": 0, "1st": 0, "1": 0, "second": 1, "2nd": 1, "2": 1, "two": 1,
                                                  "third": 2, "3rd": 2, "3": 2, "three": 2, "fourth": 3, "4th": 3, "4": 3, "four": 3]
    private static let filler: Set<String> = ["the", "a", "an", "number", "option", "link", "result", "choice", "please", "me", "up", "item", "that", "this", "of", "from", "on", "thing", "video", "post", "site", "website"]

    /// Nil when the sentence isn't about the list. An ordinary command ("open YouTube") stays a command.
    public static func parse(_ utterance: String, choices: [KikiChoice]) -> ChoicePick? {
        var u = utterance.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "[,.!?]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if ["no", "none", "none of these", "none of them", "never mind", "nevermind", "cancel", "nothing", "no thanks", "forget it", "leave it"].contains(u) { return .cancel }
        var browser: String?
        if let r = u.range(of: "\\s+(?:in|on|using) (?:the |my )?(brave|google chrome|chrome|safari|firefox|microsoft edge|edge|arc)(?: browser)?$", options: .regularExpression) {
            let name = String(u[r]).replacingOccurrences(of: "^\\s+(?:in|on|using) (?:the |my )?| browser$", with: "", options: .regularExpression)
            browser = ActionClauseParser.appName(name)
            u.removeSubrange(r)
        }
        var verb = false
        while let r = u.range(of: "^(?:hey kiki|kiki|ok|okay|yes|yeah|please|can you|could you|i want|i'd like|i would like|i'll take|i will take|i'll go with|let's go with|lets go with|go with|go for|let's try|open|show me|show|play|check out|try|pick|choose|select|i choose|i pick|then)\\b\\s*", options: .regularExpression), !r.isEmpty {
            if u[r].range(of: "\\b(open|show|play|try|pick|choose|select|go|take|check)\\b", options: .regularExpression) != nil { verb = true }
            u.removeSubrange(r)
        }
        let words = u.split(separator: " ").map(String.init)
        if words.first == "all" || u == "both" || u == "everything" { return words.count <= 4 ? .all : nil }
        let definite = words.contains("one") || words.contains("the") || words.contains("option") || words.contains("number")
        var meaningful = words.filter { !filler.contains($0) }
        if meaningful.count > 1 { meaningful.removeAll { $0 == "one" } }
        guard !meaningful.isEmpty, !choices.isEmpty, words.count <= 8 else { return nil }
        if meaningful.count == 1, let w = meaningful.first {
            if let i = w == "one" ? 0 : ordinals[w] { return i < choices.count ? .open(i, browser: browser) : nil }
            if w == "last" { return .open(choices.count - 1, browser: browser) }
            if ["youtube", "reddit", "google", "github"].contains(w), definite || !verb,
               let i = choices.firstIndex(where: { $0.source.lowercased() == w }) { return .open(i, browser: browser) }
        }
        if ["youtube", "reddit", "google", "github"].contains(meaningful.joined()) { return nil }
        // By name: "the odin project", "freecodecamp".
        guard meaningful.contains(where: { $0.count >= 4 }) else { return nil }
        let hits = choices.indices.filter { i in
            let name = choices[i].name.lowercased()
            let squashed = name.replacingOccurrences(of: " ", with: "")
            return meaningful.allSatisfy { name.split(separator: " ").map(String.init).contains($0) || squashed == meaningful.joined() }
        }
        return hits.count == 1 ? .open(hits[0], browser: browser) : nil
    }

    /// "open the second one" with no list on the table (so it isn't read as an app called "Second One").
    public static func isAboutAList(_ utterance: String) -> Bool {
        utterance.lowercased().range(of: "^(?:hey kiki |please |can you )?(?:open |show me |play )?(?:the )?(?:first|second|third|fourth|last|youtube|reddit) one(?: please)?[.!]?$", options: .regularExpression) != nil
    }
}

// MARK: - "I'll call Mom tomorrow at 8": offer a reminder

public struct ReminderOffer: Equatable, Sendable {
    public var title: String
    public var due: Date
    /// The words of the note they asked for: it is saved whether or not they want the reminder.
    public var note: String?
    public var keepNote: Bool { note != nil }
    public static let lifetime: TimeInterval = 2 * 60

    public init(title: String, due: Date, note: String? = nil) { self.title = title; self.due = due; self.note = note }

    public func when(now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = due.formatted(date: .omitted, time: .shortened)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        if days == 0 { return "today at \(time)" }
        if days == 1 { return "tomorrow at \(time)" }
        if days > 1 && days < 7 { return "on \(due.formatted(.dateTime.weekday(.wide))) at \(time)" }
        return "on \(due.formatted(.dateTime.day().month(.abbreviated))) at \(time)"
    }

    private var yours: String {
        var t = " " + title.prefix(1).lowercased() + title.dropFirst() + " "
        for (a, b) in [(" my ", " your "), (" me ", " you "), (" i ", " you ")] { t = t.replacingOccurrences(of: a, with: b) }
        return t.trimmingCharacters(in: .whitespaces).capitalizedFirst
    }

    public func question(now: Date = Date(), calendar: Calendar = .current) -> String {
        "\(yours), \(when(now: now, calendar: calendar)). \(keepNote ? "Do you want a reminder for it too?" : "Do you want me to set a reminder?")"
    }
}

public enum PlanStatement {
    private static let firstPerson = "^(?:i will|i'll|i am going to|i'm going to|i'm gonna|i am gonna|i have to|i've to|i've got to|i have got to|i need to|i must|i should|i ought to|i gotta|i got to|gotta|got to|have to|need to|i plan to|i'm planning to|(?:i want to|i wanna)(?= (?:call|text|message|email|pay|submit|send|buy|pick up|book|renew|finish|meet|visit|join|attend)\\b)|(?:i am|i'm)(?= (?:meeting|seeing|flying|leaving|catching|picking|taking|visiting|attending|travelling|traveling|calling|joining)\\b)) "
    private static let events = "meeting|appointment|flight|train|bus|call|exam|test|interview|deadline|birthday|anniversary|dinner|lunch|breakfast|standup|stand-up|demo|class|lecture|session|party|wedding|match|presentation|review|submission|delivery|checkup|check-up|reservation"
    private static let actions = "call|text|message|email|mail|ping|pay|submit|send|buy|pick up|drop|book|renew|finish|water|feed|take|meet|visit|return|file|join|attend|clean|charge|order|collect|wash|reply|review|ship|push|deploy|study|practice|pack"

    public static func parse(_ utterance: String, now: Date = Date(), calendar: Calendar = .current) -> ReminderOffer? {
        let raw = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.hasSuffix("?"), raw.count <= 200 else { return nil }
        var text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\\bp\\.m\\.?", with: "pm", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\ba\\.m\\.?", with: "am", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
        func drop(_ pattern: String) {
            while let r = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]), !r.isEmpty { text.removeSubrange(r) }
        }
        drop("^(?:hey,? kiki|kiki|hey|so|and|also|oh|okay|ok|yeah|well|um|uh|listen|fyi|just so you know)\\b[,:]?\\s+")
        drop("^(?:don't|dont) forget(?: that)?\\s+(?!to )")

        // "write a note to call my mom tomorrow at 8"
        var keepNote = false
        if let r = text.range(of: "^(?:please |can you |could you )?(?:(?:write|make|take|add|create|save|jot)(?: down)?(?: me)?(?: a| this| an)? note(?: down)?|note down|jot down)(?: (?:to|that|saying|about))?[:,]?\\s+", options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(r); keepNote = true
        }
        let lower = text.lowercased()
        func matches(_ p: String, _ s: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        if !keepNote, matches("^(?:what|when|where|who|why|how|which|is|are|do|does|did|can|could|would|should|tell|show|find|search|google|play|open|start|set|remind|create|add|save|note|if|suggest|give|recommend|help|let's|lets|don't(?! forget)|dont(?! forget)|turn|pause|stop|put|type|paste|summari|explain|translate|write|draft|make|delete|remove|cancel)\\b", lower) { return nil }
        if matches("\\b(?:to you|with you|see you|be (?:right )?back|brb|going (?:great|well|good|bad|fine)|is (?:so|very|really))\\b", lower) { return nil }
        // Habits, things that already happened, and requests that have their own command.
        if matches("\\b(?:every|usually|always|used to|was|were|had|went|did|yesterday|last (?:night|week)|remind|reminder|alarm|timer|rule|whenever)\\b", lower) { return nil }

        let (found, rest) = NaturalDate.extract(from: text, now: now, calendar: calendar)
        guard var due = found else { return nil }
        let restLower = rest.lowercased()
        let marked = keepNote || matches(firstPerson, lower) || matches("\\b(?:\(events))\\b", lower) || matches("^(?:\(actions))\\b", restLower)
        guard marked else { return nil }

        // "at 8" said in the afternoon means this evening, not tomorrow morning.
        if !matches("\\b(?:am|pm|morning|tomorrow|today|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\\b", lower),
           matches("\\bat (?:[7-9]|1[01])(?::\\d\\d)?\\b", lower) {
            let hour = calendar.component(.hour, from: due)
            if (7...11).contains(hour), let evening = calendar.date(bySettingHour: hour + 12, minute: calendar.component(.minute, from: due), second: 0, of: now), evening > now { due = evening }
        }
        // "… today" with no time, after 9 in the morning.
        if due <= now {
            let six = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now)
            due = (six.map { $0 > now.addingTimeInterval(1800) ? $0 : nil } ?? nil) ?? now.addingTimeInterval(3600)
        }

        var title = rest
        func strip(_ p: String) { title = title.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive]) }
        strip(firstPerson)
        strip("^(?:(?:there is|there's|i have|i've got|i got|we have|we've got) )(?:(?:a|an|the) )?")
        strip("^(?:to|that) ")
        strip("\\s+(?:is|starts|is at|starts at|is on|is due|due|at|on|by|before|around|is scheduled)$")
        strip("\\s+(?:is|starts|is due|due)$")
        strip("^(?:my|the|our) (?=(?:\(events))\\b)")
        title = title.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
        guard title.count >= 3 else { return nil }
        return ReminderOffer(title: title.capitalizedFirst, due: due, note: keepNote ? text.capitalizedFirst : nil)
    }
}

/// The answer to "Do you want me to set a reminder?".
public enum OfferReply: Equatable, Sendable {
    case yes(Date)
    case no

    public static func parse(_ utterance: String, offer: ReminderOffer, now: Date = Date(), calendar: Calendar = .current) -> OfferReply? {
        let u = utterance.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\\bp\\.m\\.?", with: "pm", options: .regularExpression)
            .replacingOccurrences(of: "\\ba\\.m\\.?", with: "am", options: .regularExpression)
            .replacingOccurrences(of: "[,.!?]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        func matches(_ p: String) -> Bool { u.range(of: p, options: .regularExpression) != nil }
        // A different time: "make it 9 pm", "yes but at 7", "tomorrow morning instead". Only words about the time:
        // "remind me at 8 to call dad" is a new request, not an answer to this one.
        let aboutTime: Set<String> = ["yes", "yeah", "ok", "okay", "sure", "no", "actually", "um", "please", "but", "and", "make", "it", "that", "change", "to", "set",
                                      "for", "at", "how", "about", "rather", "instead", "then", "remind", "me", "today", "tonight", "tomorrow", "monday", "tuesday",
                                      "wednesday", "thursday", "friday", "saturday", "sunday", "morning", "evening", "afternoon", "night", "in", "on", "the", "this",
                                      "am", "pm", "o'clock", "minute", "minutes", "hour", "hours", "half", "an", "a", "say", "do", "change"]
        let onlyTime = u.split(separator: " ").allSatisfy { aboutTime.contains(String($0)) || $0.range(of: "^\\d{1,3}(?::\\d{2})?(?:am|pm)?$", options: .regularExpression) != nil }
        if onlyTime, matches("\\b(?:make it|make that|change it|set it for|set it at|instead|but|rather|how about|at \\d|tomorrow|tonight|in \\d|\\d ?(?:am|pm))") {
            let (found, _) = NaturalDate.extract(from: u.replacingOccurrences(of: "\\b(?:make it|make that|change it to|set it for|set it at|how about)\\b", with: "at", options: .regularExpression)
                .replacingOccurrences(of: "\\bat (tomorrow|today|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\\b", with: "$1", options: .regularExpression), now: now, calendar: calendar)
            if let found {
                if matches("\\b(?:today|tonight|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|in \\d)") { return .yes(found) }
                let t = calendar.dateComponents([.hour, .minute], from: found)
                var hour = t.hour ?? 9
                // Keep the half of the day when no am or pm was said.
                if !matches("\\b(?:am|pm|morning|evening|night|afternoon)\\b"), calendar.component(.hour, from: offer.due) >= 12, hour < 12 { hour += 12 }
                if let d = calendar.date(bySettingHour: hour, minute: t.minute ?? 0, second: 0, of: offer.due), d > now { return .yes(d) }
                return .yes(found)
            }
        }
        if matches("^(?:no|nope|nah|no thanks|no thank you|don't|do not|not now|cancel|never ?mind|leave it|no need|skip|skip it|just the note|no just the note)(?: (?:thanks|thank you|it|that|need|bother|just the note))?$") { return .no }
        if matches("^(?:yes|yeah|yep|yup|sure|ok|okay|please|please do|do it|do that|set it|set one|set the reminder|set a reminder|remind me|go ahead|of course|sounds good|definitely|absolutely|why not|that works|perfect|haan|ha)(?: (?:yes|yeah|please|do|do it|do that|set it|thanks|sure|go ahead|remind me))*$") { return .yes(offer.due) }
        return nil
    }
}
