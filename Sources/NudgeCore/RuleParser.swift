import Foundation

// MARK: - Understanding rules and Mac-control commands from plain sentences

/// Turns an action clause ("tell me to stretch and pause the music") into safe actions.
public enum ActionClauseParser {
    private static func rx(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }
    private static func group(_ m: NSTextCheckingResult, _ i: Int, in text: String) -> String? {
        guard i < m.numberOfRanges, m.range(at: i).location != NSNotFound, let r = Range(m.range(at: i), in: text) else { return nil }
        return String(text[r])
    }
    /// `.volume(unmute)`: switch the sound back on at the level it had.
    public static let unmute = -1
    /// "turn it up" / "turn it down": a step from wherever the volume is now.
    public static let louder = -2
    public static let quieter = -3
    public static let volumeStep = 12
    private static func clean(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'.,;:!?")) }

    /// Splits "a, b and c" / "a then b" into clauses without breaking quoted text.
    static func clauses(_ text: String) -> [String] {
        var t = text.replacingOccurrences(of: " and then ", with: " then ", options: .caseInsensitive)
        for sep in [", then ", " then ", ", and ", " and also ", " and "] { t = t.replacingOccurrences(of: sep, with: "|", options: .caseInsensitive) }
        return t.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// All actions found in the text (empty if none).
    public static func parse(_ text: String) -> [RuleAction] {
        var out: [RuleAction] = []
        for c in clauses(text) { if let a = single(c) { out.append(contentsOf: a) } }
        return out
    }

    static func single(_ c: String) -> [RuleAction]? {
        let u = c.lowercased()
        // tell/remind/notify me …
        if let m = rx("^(?:please )?(?:tell|remind|notify|alert|ping|nudge) me(?: (?:to|that|about|of))? (.+)$", in: c), let body = group(m, 1, in: c) {
            let msg = clean(body).capitalizedFirst
            // "tell me" with an obvious media/other action is handled below; plain text is a notice + spoken line
            if !msg.isEmpty { return [.notify(msg), .speak(spoken(msg))] }
        }
        if let m = rx("^(?:please )?(?:say|speak|announce)(?: out loud)? (.+)$", in: c), let body = group(m, 1, in: c) {
            let msg = clean(body).capitalizedFirst; if !msg.isEmpty { return [.notify(msg), .speak(msg)] }
        }
        if let m = rx("^(?:show|display|flash|post)(?: me)?(?: a)?(?: notice| message| notification)?(?: (?:saying|that says|with))? (.+) (?:in|on) the notch$", in: c), let body = group(m, 1, in: c) {
            return [.notify(clean(body).capitalizedFirst)]
        }
        if rx("\\b(?:pause|stop|silence)\\b.*\\b(?:music|spotify|playback|song|songs|audio|player)\\b", in: u) != nil { return [.media(.pause)] }
        if rx("^(?:pause|stop)(?: it| playback)?$", in: u) != nil { return [.media(.pause)] }
        if rx("\\b(?:resume|play|start|continue|unpause)\\b.*\\b(?:music|spotify|playback|song|songs)\\b", in: u) != nil || rx("^(?:resume|unpause)(?: it| playback)?$", in: u) != nil { return [.media(.play)] }
        if rx("\\b(?:next|skip)\\b.*\\b(?:song|track)\\b|^skip$|^next$", in: u) != nil { return [.media(.next)] }
        if rx("\\b(?:previous|last|go back)\\b.*\\b(?:song|track)\\b", in: u) != nil { return [.media(.previous)] }
        switch VolumePhrases.parse(c) {
        case .set(let n)?: return [.volume(n)]
        case .mute?: return [.volume(nil)]
        case .unmute?: return [.volume(ActionClauseParser.unmute)]
        case nil: break
        }
        let bit = "(?: (?:a bit|a little|a notch|some more|more|please))*"
        if rx("^(?:turn (?:it|that) up|turn up(?: the music)?|(?:make|play) (?:it|that|the music) louder|(?:a (?:bit|little) )?louder|(?:it's |it is )?(?:too|very) (?:quiet|soft)|i (?:can't|cannot) hear (?:it|anything|that))\(bit)$", in: u) != nil { return [.volume(ActionClauseParser.louder)] }
        if rx("^(?:turn (?:it|that) down|turn down(?: the music)?|(?:make|play) (?:it|that|the music) (?:quieter|softer|lower)|(?:a (?:bit|little) )?(?:quieter|softer)|(?:it's |it is |that's |that is )?(?:too|very) loud|lower (?:it|that))\(bit)$", in: u) != nil { return [.volume(ActionClauseParser.quieter)] }
        if rx("\\b(?:mute|silence)\\b(?: (?:my|the))?(?: mac| computer| sound| volume| audio)?$", in: u) != nil { return [.volume(nil)] }
        if rx("\\b(?:lower|turn down|reduce|decrease)\\b.*\\b(?:volume|sound)\\b", in: u) != nil { return [.volume(25)] }
        if rx("\\b(?:raise|turn up|increase)\\b.*\\b(?:volume|sound)\\b", in: u) != nil { return [.volume(70)] }
        if let m = rx("(?:start|set|begin|run)(?: me)?(?: a| an)? (\\d{1,3})[- ]?(?:minute|min)s?(?: focus)? timer", in: u), let n = group(m, 1, in: u).flatMap(Int.init), (1...180).contains(n) { return [.startTimer(n)] }
        if rx("(?:start|begin)(?: a| an)? (?:focus timer|pomodoro)", in: u) != nil { return [.startTimer(25)] }
        if let m = rx("^(?:please )?(?:run|start|trigger|launch)(?: (?:my|the))? (?:shortcut )?[\"“]?(.+?)[\"”]? shortcut$", in: c) ?? rx("^(?:please )?run (?:my |the )?shortcut (?:called |named )?[\"“]?(.+?)[\"”]?$", in: c),
           let name = group(m, 1, in: c) { return [.runShortcut(clean(name))] }
        if u.contains("deep work") || u.contains("focus mode") { return [.mode(.deepWork)] }
        if u.contains("wind down") { return [.mode(.windDown)] }
        if rx("\\b(?:morning brief|daily brief|my brief|brief me)\\b", in: u) != nil { return [.brief(.morning)] }
        if rx("\\b(?:daily recap|day recap|my recap|recap my day)\\b", in: u) != nil { return [.brief(.recap)] }
        if let m = rx("^(?:please )?(?:close|quit|exit)(?: the| my)? (.+?)(?: app)?$", in: c), let raw = group(m, 1, in: c) {
            let target = clean(raw)
            let folded = target.lowercased()
            if target.isEmpty || ["it", "this", "that", "tab", "window", "this tab", "this window", "the tab", "the window"].contains(folded) { return nil }
            if folded.contains("tab") || folded.contains("window") { return nil }
            return [.quitApp(appName(target))]
        }
        if let m = rx("^(?:please )?(?:open|launch|start|bring up|go to|pull up)(?: up)?(?: (?:the|my))? (.+?)(?: (?:app|website|site|page))?$", in: c), let raw = group(m, 1, in: c) {
            let target = clean(raw)
            if target.isEmpty { return nil }
            if let url = urlFrom(target) { return [.openURL(url)] }
            if !target.contains(" ") || target.split(separator: " ").count <= 3 { return [.openApp(appName(target))] }
        }
        return nil
    }

    /// "github.com", "https://x.com/home", "x dot com" → an https URL; nil if it isn't one.
    public static func urlFrom(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " dot ", with: ".")
        if t.hasPrefix("http://") { return nil }
        if !t.hasPrefix("https://") {
            guard !t.contains(" "), let dot = t.lastIndex(of: "."), t.distance(from: dot, to: t.endIndex) >= 3 else { return nil }
            t = "https://" + t
        }
        return RuleValidator.isSafeURL(t) ? t : nil
    }

    static func appName(_ spoken: String) -> String {
        let aliases = ["vs code": "Visual Studio Code", "vscode": "Visual Studio Code", "chrome": "Google Chrome", "x code": "Xcode", "whats app": "WhatsApp",
                       "system settings": "System Settings", "settings": "System Settings", "preferences": "System Settings", "terminal": "Terminal", "system preferences": "System Settings", "brave": "Brave Browser", "edge": "Microsoft Edge", "chat gpt": "ChatGPT", "chatgpt": "ChatGPT", "apple music": "Music", "music app": "Music", "app store": "App Store", "facetime": "FaceTime", "textedit": "TextEdit", "photos": "Photos", "finder": "Finder", "grok": "Grok", "grok bot": "Grok Bot", "grokbot": "Grok Bot"]
        let key = spoken.lowercased()
        return aliases[key] ?? spoken.split(separator: " ").map { $0.capitalizedFirst }.joined(separator: " ")
    }

    /// First-person wording for speech: "plug in my charger" → "plug in your charger".
    public static func spoken(_ msg: String) -> String {
        var t = msg
        for (a, b) in [(" my ", " your "), ("My ", "Your "), (" me ", " you ")] { t = t.replacingOccurrences(of: a, with: b) }
        if t.lowercased().hasPrefix("my ") { t = "Your " + t.dropFirst(3) }
        return t
    }
}

public struct ParsedRule: Equatable, Sendable {
    public var trigger: RuleTrigger
    public var actions: [RuleAction]
    public init(trigger: RuleTrigger, actions: [RuleAction]) { self.trigger = trigger; self.actions = actions }
}

public enum RuleParser {
    private static func rx(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }
    private static func group(_ m: NSTextCheckingResult, _ i: Int, in text: String) -> String? {
        guard i < m.numberOfRanges, m.range(at: i).location != NSNotFound, let r = Range(m.range(at: i), in: text) else { return nil }
        return String(text[r])
    }

    /// Words that suggest a standing rule rather than a one-off request.
    public static func looksLikeRule(_ utterance: String) -> Bool {
        let u = utterance.lowercased()
        let cues = ["whenever", "every time", "each time", "when i ", "when my ", "when a ", "when the ", "when it ", "when there", "if my ", "every day", "every morning", "every evening",
                    "every night", "every weekday", "every weekend", "every hour", "every monday", "every tuesday", "every wednesday", "every thursday", "every friday",
                    "every saturday", "every sunday", "every other", "daily at", "from now on", "always ", "before every", "before each", "before any", "after every"]
        if cues.contains(where: { u.contains($0) }) { return true }
        if ["when ", "whenever ", "if "].contains(where: { u.hasPrefix($0) }) { return true }
        if rx("\\bevery \\d+ ?(minutes?|mins?|hours?)\\b", in: u) != nil { return true }
        if rx("\\bat \\d{1,2}(:\\d{2})? ?(am|pm)? (every|on|daily)", in: u) != nil { return true }
        return false
    }

    /// Splits a sentence into its trigger part and its action part, in either order
    /// ("when my battery hits 30%, tell me…", "every weekday at 6pm remind me…", "pause the music whenever a meeting starts").
    static func split(_ text: String) -> (trigger: String, action: String)? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for lead in ["hey kiki ", "kiki ", "please ", "from now on ", "can you ", "could you ", "i want you to ", "i want kiki to ", "always "] where t.lowercased().hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        let words = t.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        guard words.count >= 3 else { return nil }
        func join(_ r: Range<Int>) -> String { words[r].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;")) }
        // trigger first
        for i in 2..<words.count {
            let head = join(0..<i), tail = join(i..<words.count)
            let tailTrimmed = tail.lowercased().hasPrefix("then ") ? String(tail.dropFirst(5)) : tail
            if triggerOf(head) != nil, !ActionClauseParser.parse(tailTrimmed).isEmpty { return (head, tailTrimmed) }
        }
        // action first
        for i in 1..<(words.count - 1) {
            let head = join(0..<i), tail = join(i..<words.count)
            if !ActionClauseParser.parse(head).isEmpty, triggerOf(tail) != nil { return (tail, head) }
        }
        return nil
    }

    public static func parse(_ utterance: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedRule? {
        guard looksLikeRule(utterance), let (tText, aText) = split(utterance), let trigger = triggerOf(tText) else { return nil }
        let actions = ActionClauseParser.parse(aText)
        guard !actions.isEmpty else { return nil }
        return ParsedRule(trigger: trigger, actions: Array(actions.prefix(4)))
    }

    // MARK: Triggers

    static func hourMinute(_ h: String?, _ m: String?, _ ap: String?) -> (Int, Int)? {
        guard let h, var hour = Int(h), (0...23).contains(hour) else { return nil }
        let minute = m.flatMap(Int.init) ?? 0
        guard (0...59).contains(minute) else { return nil }
        if let ap = ap?.lowercased().replacingOccurrences(of: ".", with: "") {
            if hour == 12 { hour = ap.hasPrefix("a") ? 0 : 12 } else if ap.hasPrefix("p") { hour += 12 }
        } else if (1...6).contains(hour) { hour += 12 }   // "at 5" = 5 pm
        return (hour, minute)
    }

    static func daysOf(_ u: String) -> [Int]? {
        if u.contains("weekday") || u.contains("work day") || u.contains("workday") { return RuleSchedule.weekdays }
        if u.contains("weekend") { return RuleSchedule.weekend }
        let names = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7]
        let found = names.filter { u.contains($0.key) }.map(\.value).sorted()
        return found.isEmpty ? nil : found
    }

    public static func triggerOf(_ text: String) -> RuleTrigger? {
        let u = text.lowercased()
        // meetings
        if let m = rx("(\\d{1,2}) ?(?:minutes?|mins?) (?:before|ahead of|prior to) (?:a|an|my|any|every|each|the)? ?(?:meeting|call|event|appointment)s?", in: u), let n = group(m, 1, in: u).flatMap(Int.init), (1...60).contains(n) { return .calendar(minutesBefore: n) }
        if rx("(?:before|ahead of) (?:every|each|any|a|my) (?:meeting|call|event)", in: u) != nil { return .calendar(minutesBefore: 5) }
        if rx("(?:meeting|call|event)s? (?:start|starts|begin|begins)|(?:a|my|every|each) (?:meeting|call) (?:is )?(?:starting|about to start)", in: u) != nil { return .calendar(minutesBefore: 0) }
        // battery / charger
        if let m = rx("(?:battery|charge)(?: level| percentage)?(?: is| gets| get| drops| drop| goes| go| falls| fall| hits| hit| reaches| reach| dips| dip)?(?: down)?(?: to| below| under| at| lower than)? (\\d{1,2}) ?%?", in: u), let n = group(m, 1, in: u).flatMap(Int.init), (3...90).contains(n) { return .batteryBelow(n) }
        if rx("battery (?:is |gets |runs |running )?(?:low|dying|almost empty)", in: u) != nil { return .batteryBelow(20) }
        if rx("(?:plug|plugs|plugged) (?:in|into)|charger (?:is )?(?:connected|plugged)|start charging|(?:connect|connected) (?:the |my )?charger", in: u) != nil { return .chargerConnected }
        if rx("unplug|unplugged|charger (?:is )?(?:disconnected|removed|unplugged)|stop charging|disconnect (?:the |my )?charger", in: u) != nil { return .chargerDisconnected }
        // bluetooth
        let btText = u.replacingOccurrences(of: "^(?:when|whenever|if|every time|each time)\\s+", with: "", options: .regularExpression)
        if let m = rx("(?:my |the |any )?([a-z0-9' -]{2,30}?) (connects|connect|connected|disconnects|disconnect|disconnected)\\b", in: btText), let who = group(m, 1, in: btText), let verb = group(m, 2, in: btText),
           !["download", "downloads", "meeting", "timer", "charger", "mac", "laptop", "it"].contains(who.trimmingCharacters(in: .whitespaces)) {
            let name = who.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "bluetooth device", with: "").replacingOccurrences(of: "bluetooth", with: "").replacingOccurrences(of: "device", with: "").trimmingCharacters(in: .whitespaces)
            let generic = ["", "any", "a", "something", "a device"].contains(name)
            return .bluetooth(connected: verb.lowercased().hasPrefix("connect"), nameContains: generic ? nil : name)
        }
        // downloads
        if rx("download", in: u) != nil, rx("finish|complete|done|ready|end", in: u) != nil {
            var ext: String?
            if let m = rx("\\.([a-z0-9]{2,5})\\b", in: u) ?? rx("\\b(dmg|pdf|zip|mp4|mov|png|jpg|jpeg|pkg|csv|docx|xlsx|pptx|iso|app|mp3|txt|json)\\b(?: file| download)?", in: u) { ext = group(m, 1, in: u) }
            var part: String?
            if let m = rx("(?:named|called|with|containing)\\s+[\"“']?([a-z0-9 _-]{2,30})[\"”']?(?: in (?:the |its )?name)? ", in: u + " ") { part = group(m, 1, in: u + " ")?.trimmingCharacters(in: .whitespaces) }
            return .download(ext: ext, nameContains: part)
        }
        // timers
        if rx("timer (?:ends|end|finishes|finish|is done|goes off|runs out|completes|rings)|(?:focus )?(?:session|timer) (?:is )?(?:over|done)", in: u) != nil { return .timerFinished }
        // wake / app
        if rx("(?:wake|open|unlock)(?:s)? (?:up )?(?:my|the) (?:mac|laptop|computer|macbook)|(?:mac|laptop|computer) wakes", in: u) != nil { return .wake }
        if let m = rx("(?:i |you )?(?:open|opens|launch|launches|start|starts|switch to|switches to|use|using) (?:the |my )?([a-z0-9 .+-]{2,28}?)(?: app)?$", in: u), let app = group(m, 1, in: u)?.trimmingCharacters(in: .whitespaces),
           !app.isEmpty, !["my", "the", "a", "an", "it", "this", "that", "my mac", "my laptop", "a meeting", "the meeting", "a timer", "my computer", "my macbook"].contains(app), rx("(?:^|\\b)(?:when|whenever|every time|each time|if)\\b", in: u) != nil {
            return .appOpened(ActionClauseParser.appName(app))
        }
        // time of day
        return timeTrigger(u)
    }

    static func timeTrigger(_ u: String) -> RuleTrigger? {
        if let m = rx("every (\\d{1,3}|an?|other) ?(minutes?|mins?|hours?|hrs?)\\b", in: u) ?? rx("every (hour|half hour|half an hour|30 minutes)\\b", in: u) {
            let a = group(m, 1, in: u) ?? ""
            var mins = 60
            if a == "half hour" || a == "half an hour" { mins = 30 }
            else if a == "hour" { mins = 60 }
            else if let unit = group(m, 2, in: u) {
                let n = Int(a) ?? 1
                mins = unit.hasPrefix("h") ? n * 60 : n
            }
            guard mins >= 5, mins <= 24 * 60 else { return nil }
            return .time(RuleSchedule(everyMinutes: mins))
        }
        let days = daysOf(u)
        var hm: (Int, Int)?
        if let m = rx("\\bat (\\d{1,2})(?::(\\d{2}))? ?(am|pm|a\\.m\\.|p\\.m\\.)?", in: u) ?? rx("\\b(\\d{1,2})(?::(\\d{2}))? ?(am|pm|a\\.m\\.|p\\.m\\.)\\b", in: u) { hm = hourMinute(group(m, 1, in: u), group(m, 2, in: u), group(m, 3, in: u)) }
        if hm == nil {
            if u.contains("morning") { hm = (9, 0) } else if u.contains("evening") { hm = (18, 0) } else if u.contains("night") || u.contains("bedtime") { hm = (22, 0) }
            else if u.contains("noon") || u.contains("lunch") { hm = (12, 30) } else if u.contains("afternoon") { hm = (15, 0) }
        }
        let recurring = u.contains("every") || u.contains("daily") || u.contains("each ") || u.contains("weekday") || u.contains("weekend") || days != nil
        guard let (h, mi) = hm, recurring else { return nil }
        return .time(RuleSchedule(days: days ?? [], hour: h, minute: mi))
    }
}

/// Managing rules by voice, and one-off Mac control commands.
public enum RuleCommands {
    public static func isQuestion(_ utterance: String) -> Bool {
        let u = utterance.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if ["whenever", "every time", "each time", "from now on"].contains(where: u.contains) { return false }
        // "Find out when the museum opens": an answer is wanted, not a rule.
        if u.range(of: #"^((hey kiki|kiki|please|can you|could you|would you)[, ]+)*(find out|look up|search( for)?|figure out|check|do you know|any idea) (when|what|who|which|where|why|how|if|whether)\b"#,
                   options: .regularExpression) != nil { return true }
        return ["what ", "what's", "whats ", "who ", "why ", "how ", "which ", "is it ", "are ", "should ", "does ", "do you ", "can i ", "when is", "when does", "when was", "when did"].contains(where: u.hasPrefix) || u.hasSuffix("?") && u.hasPrefix("when ")
    }

    /// "what rules do I have", "delete the airpods rule", "turn off the battery rule".
    public static func manage(_ utterance: String) -> ProIntent? {
        let u = utterance.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        if ["what rules do i have", "what rules have i made", "list my rules", "list rules", "show my rules", "show me my rules", "what are my rules", "my rules", "what automations do i have", "show my automations", "list my automations", "what do my rules do"].contains(u) || u.hasPrefix("what rules") { return .listRules }
        let rxs: [(String, Bool?)] = [
            ("^(?:please )?(?:delete|remove|forget|cancel|get rid of) (?:the |my )?(.+?) rule$", nil),
            ("^(?:please )?(?:turn off|disable|pause|stop|switch off) (?:the |my )?(.+?) rule$", false),
            ("^(?:please )?(?:turn on|enable|resume|switch on) (?:the |my )?(.+?) rule$", true),
        ]
        for (p, on) in rxs {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]), let m = re.firstMatch(in: u, range: NSRange(u.startIndex..., in: u)),
                  let r = Range(m.range(at: 1), in: u) else { continue }
            let q = String(u[r])
            if let on { return .toggleRule(q, enabled: on) }
            return .deleteRule(q)
        }
        if ["delete all my rules", "remove all my rules", "delete all rules", "remove all rules", "clear my rules"].contains(u) { return .deleteRule("*all") }
        return nil
    }

    /// A one-off command ("pause the music", "open Xcode", "set the volume to 30") that is not a standing rule.
    public static func control(_ utterance: String) -> [RuleAction]? {
        let t = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        // Before the rule check: a search query may well contain "when my …".
        if let browsing = BrowserCommandParser.parse(t) { return browsing }
        if RuleParser.looksLikeRule(t) { return nil }
        for lead in ["hey kiki ", "kiki ", "please ", "can you ", "could you ", "would you "] where t.lowercased().hasPrefix(lead) { return control(String(t.dropFirst(lead.count))) }
        if let app = AppCommandParser.parse(t) { return app }
        let actions = ActionClauseParser.parse(t)
        guard !actions.isEmpty, ActionClauseParser.clauses(t).count <= 3 else { return nil }
        // "tell me …" is chat, "say …" is chat; only real Mac control counts here.
        let real = actions.filter { a in if case .notify = a { return false }; if case .speak = a { return false }; return true }
        return real.isEmpty ? nil : Array(real.prefix(3))
    }
}

/// Model-assisted reading of rule sentences the keyword parser couldn't read. The model's JSON is untrusted:
/// it is mapped onto the fixed trigger/action set and validated like any other rule.
public enum RuleClassifier {
    public static let instructions = """
    You turn a spoken automation request for the Mac assistant Kiki into JSON. Reply with JSON only, no other text.
    If the request is NOT a standing rule (a question, a one-off command, small talk) reply {"is_rule": false}.
    Otherwise reply:
    {"is_rule": true,
     "trigger": {"type": "<battery_below | charger_connected | charger_disconnected | bluetooth_connect | bluetooth_disconnect | download | meeting | timer_finished | app_opened | wake | time>",
                 "value": "<battery percent; device name; file extension; minutes before the meeting; app name; else empty>",
                 "days": "<weekdays | weekend | daily | a weekday name; only for type time>",
                 "time": "<HH:MM 24-hour; only for type time>", "every_minutes": <number or 0>},
     "actions": [{"type": "<notify | speak | media | volume | timer | open_app | open_url | shortcut | mode | brief>",
                  "value": "<message text; play/pause/next/previous; volume 0-100 or mute; minutes; app name; https link; shortcut name; deep_work/wind_down/normal; morning/recap>"}]}
    Use at most 4 actions. "tell me X" is a notify action with the text X. Examples:
    "when my battery hits 30 percent tell me to plug in" -> {"is_rule":true,"trigger":{"type":"battery_below","value":"30"},"actions":[{"type":"notify","value":"Plug in"}]}
    "every weekday at 6 pm remind me to stretch" -> {"is_rule":true,"trigger":{"type":"time","days":"weekdays","time":"18:00","every_minutes":0},"actions":[{"type":"notify","value":"Stretch"}]}
    "when my airpods connect play some music" -> {"is_rule":true,"trigger":{"type":"bluetooth_connect","value":"airpods"},"actions":[{"type":"media","value":"play"}]}
    "what should I do when my battery is low" -> {"is_rule":false}
    """

    public static func prompt(_ utterance: String) -> String { "Request: " + utterance }

    public static func parse(_ reply: String) -> ParsedRule? {
        guard let o = JSONExtract.object(in: reply), (o["is_rule"] as? Bool) == true,
              let t = o["trigger"] as? [String: Any], let type = (t["type"] as? String)?.lowercased(),
              let acts = o["actions"] as? [[String: Any]], !acts.isEmpty else { return nil }
        func str(_ d: [String: Any], _ k: String) -> String {
            if let s = d[k] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let n = d[k] as? NSNumber { return n.stringValue }
            return ""
        }
        let value = str(t, "value")
        let trigger: RuleTrigger
        switch type {
        case "battery_below": guard let n = Int(value.filter(\.isNumber)), (3...90).contains(n) else { return nil }; trigger = .batteryBelow(n)
        case "charger_connected": trigger = .chargerConnected
        case "charger_disconnected": trigger = .chargerDisconnected
        case "bluetooth_connect", "bluetooth_disconnect": trigger = .bluetooth(connected: type == "bluetooth_connect", nameContains: value.isEmpty ? nil : value.lowercased())
        case "download": trigger = .download(ext: value.isEmpty ? nil : value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")), nameContains: nil)
        case "meeting": trigger = .calendar(minutesBefore: Int(value.filter(\.isNumber)) ?? 0)
        case "timer_finished": trigger = .timerFinished
        case "app_opened": guard !value.isEmpty else { return nil }; trigger = .appOpened(ActionClauseParser.appName(value))
        case "wake": trigger = .wake
        case "time":
            let every = Int(str(t, "every_minutes")) ?? 0
            if every > 0 { trigger = .time(RuleSchedule(everyMinutes: every)); break }
            let parts = str(t, "time").split(separator: ":")
            guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1].prefix(2)), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
            let d = str(t, "days").lowercased()
            let days: [Int] = d.contains("weekday") ? RuleSchedule.weekdays : (d.contains("weekend") ? RuleSchedule.weekend : (RuleParser.daysOf(d) ?? []))
            trigger = .time(RuleSchedule(days: days, hour: h, minute: m))
        default: return nil
        }
        var actions: [RuleAction] = []
        for a in acts.prefix(4) {
            guard let at = (a["type"] as? String)?.lowercased() else { continue }
            let v = str(a, "value")
            switch at {
            case "notify": if !v.isEmpty { actions.append(.notify(v.capitalizedFirst)); actions.append(.speak(ActionClauseParser.spoken(v.capitalizedFirst))) }
            case "speak": if !v.isEmpty { actions.append(.speak(v)) }
            case "media": if let m = RuleMedia(rawValue: v.lowercased()) { actions.append(.media(m)) }
            case "volume": if v.lowercased() == "mute" { actions.append(.volume(nil)) } else if let n = Int(v.filter(\.isNumber)), (0...100).contains(n) { actions.append(.volume(n)) }
            case "timer": if let n = Int(v.filter(\.isNumber)), (1...180).contains(n) { actions.append(.startTimer(n)) }
            case "open_app": if !v.isEmpty { actions.append(.openApp(ActionClauseParser.appName(v))) }
            case "open_url": if let u = ActionClauseParser.urlFrom(v) { actions.append(.openURL(u)) }
            case "shortcut": if !v.isEmpty { actions.append(.runShortcut(v)) }
            case "mode": if v.contains("deep") { actions.append(.mode(.deepWork)) } else if v.contains("wind") { actions.append(.mode(.windDown)) } else if v.contains("normal") { actions.append(.mode(.normal)) }
            case "brief": actions.append(.brief(v.lowercased().contains("recap") ? .recap : .morning))
            default: break
            }
        }
        guard !actions.isEmpty else { return nil }
        let rule = KikiRule(trigger: trigger, actions: actions)
        return RuleValidator.problem(rule) == nil ? ParsedRule(trigger: trigger, actions: actions) : nil
    }
}

/// Finds the app the user meant among the installed ones: "xcode" → "Xcode", "vs code" → "Visual Studio Code".
public enum AppNameMatcher {
    static func fold(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }; if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i]
            for j in 1...b.count { cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))) }
            prev = cur
        }
        return prev[b.count]
    }

    public static func best(_ query: String, in names: [String]) -> String? {
        let q = fold(query)
        guard q.count >= 2 else { return nil }
        if let exact = names.first(where: { fold($0) == q }) { return exact }
        if let prefix = names.filter({ fold($0).hasPrefix(q) }).min(by: { $0.count < $1.count }) { return prefix }
        if let contains = names.filter({ fold($0).contains(q) }).min(by: { $0.count < $1.count }) { return contains }
        // tolerate a mis-heard letter or two ("x code", "xcod")
        let qc = Array(q)
        let scored = names.map { n -> (String, Int) in (n, distance(qc, Array(fold(n).prefix(qc.count + 2)))) }
        if let b = scored.min(by: { $0.1 < $1.1 }), b.1 <= (qc.count >= 6 ? 2 : 1) { return b.0 }
        return nil
    }
}
