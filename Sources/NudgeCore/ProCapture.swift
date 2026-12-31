import Foundation

// MARK: - Natural dates ("tomorrow at 9", "in 30 minutes", "friday")

public enum NaturalDate {
    static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45, "forty five": 45,
        "sixty": 60, "a": 1, "an": 1, "couple of": 2, "a couple of": 2, "few": 3, "a few": 3,
    ]

    /// Speech recognition often writes numbers as words: "in one minute", "in an hour", "in half an hour".
    /// Rewrites only these relative phrases into digits ("in 1 minute"), leaving the rest of the sentence alone.
    public static func normalizeRelative(_ text: String) -> String {
        var t = text
        func rep(_ pattern: String, _ template: String) {
            t = t.replacingOccurrences(of: pattern, with: template, options: [.regularExpression, .caseInsensitive])
        }
        rep("\\bin half an hour\\b", "in 30 minutes")
        rep("\\bin half a hour\\b", "in 30 minutes")
        rep("\\bin an hour and a half\\b", "in 90 minutes")
        rep("\\bin (?:a|one) quarter of an hour\\b", "in 15 minutes")
        guard let re = try? NSRegularExpression(pattern: "\\bin (a couple of|a few|couple of|few|forty-five|forty five|eleven|twelve|fifteen|twenty|thirty|forty|sixty|one|two|three|four|five|six|seven|eight|nine|ten|an|a) (seconds?|secs?|minutes?|mins?|hours?|hrs?)\\b",
                                                options: [.caseInsensitive]) else { return t }
        var out = t
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
            guard let wr = Range(m.range(at: 1), in: t), let n = numberWords[String(t[wr]).lowercased()],
                  let full = Range(m.range, in: out), let ur = Range(m.range(at: 2), in: t) else { continue }
            out.replaceSubrange(full, with: "in \(n) \(t[ur])")
        }
        return out
    }

    /// "8 in the evening", "tomorrow night", "at 8 tonight": puts am or pm on the time so it isn't read as morning.
    public static func normalizeDayParts(_ text: String) -> String {
        let parts = "\\b(?:(today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday) (morning|afternoon|evening|night)|in the (morning|afternoon|evening)|at (night)|(tonight)|this (morning|afternoon|evening))\\b"
        guard let re = try? NSRegularExpression(pattern: parts, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let whole = Range(m.range, in: text) else { return text }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]).lowercased() } }
        let day = group(1)
        let part = group(2) ?? group(3) ?? group(4) ?? group(5) ?? group(6) ?? ""
        let suffix = part == "morning" ? "am" : "pm"
        var t = text
        // "tonight" and "this evening" already mean today; keep them. The others are reduced to the day.
        let keep = group(5) != nil || group(6) != nil
        if !keep { t.replaceSubrange(whole, with: day ?? "") }
        let timed = "\\b(at (\\d{1,2})(:\\d{2})?)(?![\\d:])(?! ?(?:am|pm|a\\.m|p\\.m|minutes?|mins?|hours?))"
        let bare = "(?<![:\\d])\\b((\\d{1,2})(:\\d{2})?)(?= (?:tonight|this (?:morning|afternoon|evening))\\b|\\s*$)"
        for pattern in [timed, bare] {
            if let r = t.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                t.insert(contentsOf: suffix, at: r.upperBound)
                return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            }
        }
        if t.range(of: "\\b\\d{1,2}(?::\\d{2})? ?(?:am|pm)\\b|\\bin \\d", options: [.regularExpression, .caseInsensitive]) == nil, !keep {
            let hour = part == "evening" ? "7pm" : (part == "night" ? "9pm" : (part == "afternoon" ? "3pm" : "9am"))
            t += " at \(hour)"
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// Finds one date phrase in `text`. Returns the date and the text with the phrase removed.
    public static func extract(from raw: String, now: Date, calendar: Calendar = .current) -> (date: Date?, rest: String) {
        let text = normalizeDayParts(normalizeRelative(raw))
        let lower = text.lowercased()

        func clean(_ s: String) -> String {
            var t = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
            // "…the deck by" (the date phrase was removed): drop the dangling preposition.
            t = t.replacingOccurrences(of: "\\s+(by|on|at|before|until|for|in|this|next)$", with: "", options: [.regularExpression, .caseInsensitive])
            return t.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
        }
        func remove(_ r: NSRange) -> String {
            guard let rr = Range(r, in: text) else { return clean(text) }
            var t = text; t.removeSubrange(rr); return clean(t)
        }
        func match(_ pattern: String) -> NSTextCheckingResult? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            return re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower))
        }
        func group(_ m: NSTextCheckingResult, _ i: Int) -> String? {
            guard i < m.numberOfRanges, let r = Range(m.range(at: i), in: lower) else { return nil }
            return String(lower[r])
        }
        func at(_ base: Date, hour: Int, minute: Int = 0) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)
        }
        func hourMinute(_ h: String?, _ m: String?, _ ap: String?) -> (Int, Int)? {
            guard let h, var hour = Int(h), (0...23).contains(hour) else { return nil }
            let minute = m.flatMap(Int.init) ?? 0
            guard (0...59).contains(minute) else { return nil }
            if let ap {
                if hour == 12 { hour = ap.hasPrefix("a") ? 0 : 12 } else if ap.hasPrefix("p") { hour += 12 }
            } else if hour >= 1 && hour <= 6 { hour += 12 }   // "at 5" means 5pm
            return (hour, minute)
        }

        // in 30 seconds / in 30 minutes / in 2 hours
        if let m = match("\\bin (\\d{1,3}) ?(seconds?|secs?|minutes?|mins?|hours?|hrs?)\\b"), let n = group(m, 1).flatMap(Int.init), let u = group(m, 2) {
            let secs = u.hasPrefix("h") ? n * 3600 : (u.hasPrefix("s") ? n : n * 60)
            return (now.addingTimeInterval(TimeInterval(secs)), remove(m.range))
        }
        // day word + optional time
        let dayPattern = "\\b(today|tonight|day after tomorrow|tomorrow|this morning|this afternoon|this evening|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\\b"
        let timePattern = "(?:\\bat\\s+)?(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)?"
        let dayM = match(dayPattern)
        // time with explicit "at" or am/pm
        var timeM: NSTextCheckingResult?
        if let m = match("\\bat\\s+(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)?") { timeM = m }
        else if let m = match("\\b(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)") { timeM = m }
        _ = timePattern

        var base = now
        var dayWord: String?
        if let dayM, let w = group(dayM, 1) {
            dayWord = w
            switch w {
            case "tomorrow": base = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            case "day after tomorrow": base = calendar.date(byAdding: .day, value: 2, to: now) ?? now
            case "today", "tonight", "this morning", "this afternoon", "this evening": break
            default:
                let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
                if let idx = names.firstIndex(of: w) {
                    let today = calendar.component(.weekday, from: now) - 1
                    var delta = (idx - today + 7) % 7
                    if delta == 0 { delta = 7 }
                    base = calendar.date(byAdding: .day, value: delta, to: now) ?? now
                }
            }
        }
        if dayWord != nil || timeM != nil {
            var hm: (Int, Int)?
            if let t = timeM { hm = hourMinute(group(t, 1), group(t, 2), group(t, 3).map { $0.replacingOccurrences(of: ".", with: "") }) }
            if hm == nil {
                switch dayWord {
                case "tonight", "this evening": hm = (19, 0)
                case "this afternoon": hm = (15, 0)
                default: hm = (9, 0)
                }
            }
            guard let (h, mi) = hm, var date = at(base, hour: h, minute: mi) else { return (nil, clean(text)) }
            if dayWord == nil, date <= now { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }   // "at 9am" already passed -> tomorrow
            // Remove both phrases (later range first so offsets stay valid).
            var ranges = [NSRange]()
            if let d = dayM { ranges.append(d.range) }
            if let t = timeM { ranges.append(t.range) }
            var out = text
            for r in ranges.sorted(by: { $0.location > $1.location }) {
                if let rr = Range(r, in: out) { out.removeSubrange(rr) }
            }
            return (date, clean(out))
        }
        return (nil, clean(text))
    }
}

// MARK: - Quick capture (Reminders / Notes) and promises

public struct QuickCapture: Equatable, Sendable {
    public enum Kind: String, Sendable { case reminder, note, promise }
    public var kind: Kind
    public var title: String
    public var due: Date?

    public init(kind: Kind, title: String, due: Date? = nil) { self.kind = kind; self.title = title; self.due = due }

    public var destination: String {
        switch kind { case .reminder: return "Reminders"; case .note: return "Notes"; case .promise: return "Kiki's promise list" }
    }

    /// What Kiki says after saving: "Okay, I'll remind you to call your mom in 1 minute."
    public func spokenConfirmation(now: Date = Date(), calendar: Calendar = .current) -> String {
        func you(_ s: String) -> String {
            var t = s.prefix(1).lowercased() + s.dropFirst()
            for (a, b) in [(" my ", " your "), ("my ", "your "), (" me ", " you ")] { t = t.replacingOccurrences(of: a, with: b) }
            if t.hasPrefix("my ") { t = "your " + t.dropFirst(3) }
            return t
        }
        switch kind {
        case .reminder:
            guard let due else { return "Okay, I added a reminder to \(you(title))." }
            let secs = due.timeIntervalSince(now)
            var when: String
            if secs < 90 { let n = max(1, Int(secs.rounded())); when = secs < 55 ? "in \(n) second\(n == 1 ? "" : "s")" : "in 1 minute" }
            else if secs < 3600 { let n = Int((secs / 60).rounded()); when = "in \(n) minutes" }
            else if calendar.isDate(due, inSameDayAs: now) { when = "at " + due.formatted(date: .omitted, time: .shortened) }
            else { when = due.formatted(.dateTime.weekday(.wide)) + " at " + due.formatted(date: .omitted, time: .shortened) }
            return "Okay, I'll remind you to \(you(title)) \(when)."
        case .note: return "Okay, I saved that note."
        case .promise: return "Okay, I'll remember that."
        }
    }

    public var dueText: String? {
        due.map { $0.formatted(date: Calendar.current.isDateInToday($0) ? .omitted : .abbreviated, time: .shortened) }
    }

    public static func parse(_ utterance: String, now: Date = Date(), calendar: Calendar = .current) -> QuickCapture? {
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        func after(_ prefixes: [String]) -> String? {
            for p in prefixes {
                if let r = lower.range(of: p) {
                    let tail = String(text[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,:.-"))
                    if !tail.isEmpty { return tail }
                }
            }
            return nil
        }
        // Promises first: "I promised Sam the report by Friday", "remember I told Priya I'd call her".
        if let tail = after(["i promised ", "i told ", "i said i would ", "i said i'd ", "i owe "]) {
            let (d, rest) = NaturalDate.extract(from: tail, now: now, calendar: calendar)
            return QuickCapture(kind: .promise, title: rest.isEmpty ? tail : rest, due: d)
        }
        if let tail = after(["remind me to ", "remind me about ", "remind me ", "set a reminder to ", "set a reminder for me to ", "set me a reminder to ", "set a reminder ", "set reminder ", "create a reminder to ", "create a reminder ",
                             "add a reminder to ", "add a reminder ", "make a reminder to ", "reminder to ", "reminder: ", "ping me to ", "ping me ", "don't let me forget to ", "dont let me forget to ", "don't forget to ", "alert me to ", "nudge me to "]) {
            let (d, rest) = NaturalDate.extract(from: tail, now: now, calendar: calendar)
            let title = (rest.isEmpty ? tail : rest).replacingOccurrences(of: "^(?:to|that) ", with: "", options: [.regularExpression, .caseInsensitive])
            return QuickCapture(kind: .reminder, title: title.capitalizedFirst, due: d)
        }
        if let tail = after(["note that ", "take a note ", "make a note ", "note down ", "jot down ", "jot this down ", "save a note ", "save this note ", "add a note ", "create a note ", "note: ", "write down ", "write this down "]) {
            return QuickCapture(kind: .note, title: tail.capitalizedFirst)
        }
        return nil
    }
}

/// A reminder Kiki will show in the notch (and say) when it is due.
public struct ScheduledReminder: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var due: Date
    public var fired: Bool
    public init(id: String = UUID().uuidString, title: String, due: Date, fired: Bool = false) { self.id = id; self.title = title; self.due = due; self.fired = fired }

    /// The next one still waiting, plus the ones that came due while the app was closed (within `lateLimit`).
    public static func next(_ all: [ScheduledReminder]) -> ScheduledReminder? { all.filter { !$0.fired }.min { $0.due < $1.due } }
    public static let lateLimit: TimeInterval = 30 * 60
    /// Spoken form of a due reminder: "Reminder. Call your mom."
    public var spoken: String {
        var t = title.prefix(1).lowercased() + title.dropFirst()
        for (a, b) in [(" my ", " your "), (" me ", " you ")] { t = t.replacingOccurrences(of: a, with: b) }
        if t.hasPrefix("my ") { t = "your " + t.dropFirst(3) }
        return "Reminder. " + t.capitalizedFirst + "."
    }
}

public struct Promise: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var due: Date?
    public var created: Date
    public var done: Bool

    public init(id: String = UUID().uuidString, text: String, due: Date? = nil, created: Date = Date(), done: Bool = false) {
        self.id = id; self.text = text; self.due = due; self.created = created; self.done = done
    }
}

public enum PromiseBook {
    public static func open(_ all: [Promise]) -> [Promise] {
        all.filter { !$0.done }.sorted { ($0.due ?? .distantFuture, $0.created) < ($1.due ?? .distantFuture, $1.created) }
    }
    /// The next promise that has a due time in the future (for the single reminder timer).
    public static func nextDue(_ all: [Promise], after now: Date) -> Promise? {
        open(all).first { ($0.due ?? .distantPast) > now }
    }
}

// MARK: - Clipboard memory

public struct ClipEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var date: Date
    public init(id: String = UUID().uuidString, text: String, date: Date) { self.id = id; self.text = text; self.date = date }

    public var isLink: Bool { text.hasPrefix("http://") || text.hasPrefix("https://") }
    public var preview: String { SystemHUD.clipPreview(text, limit: 90) }
}

public struct ClipMemory: Codable, Equatable, Sendable {
    public static let capacity = 40
    public static let maxAge: TimeInterval = 3 * 86_400
    public static let maxLength = 2_000
    public private(set) var entries: [ClipEntry] = []
    public init() {}

    /// Returns false when the text was refused (secret, empty, same as the last one).
    @discardableResult
    public mutating func add(_ raw: String, at date: Date = Date()) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !ClipboardPolicy.looksSecret(t) else { return false }
        let text = String(t.prefix(Self.maxLength))
        if entries.last?.text == text { return false }
        entries.append(ClipEntry(text: text, date: date))
        prune(now: date)
        return true
    }

    public mutating func prune(now: Date) {
        entries.removeAll { now.timeIntervalSince($0.date) > Self.maxAge }
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
    }

    public mutating func forget() { entries = [] }

    public func today(now: Date, calendar: Calendar = .current) -> Int { entries.filter { calendar.isDate($0.date, inSameDayAs: now) }.count }

    /// Best matches for a spoken question, newest first.
    public func recall(_ utterance: String, now: Date = Date(), calendar: Calendar = .current, limit: Int = 3) -> [ClipEntry] {
        let q = ClipRecall.parse(utterance, now: now, calendar: calendar)
        var pool = entries.filter { e in q.window.map { $0.contains(e.date) } ?? true }
        if q.wantsLink { pool = pool.filter(\.isLink) }
        if !q.keywords.isEmpty {
            let scored = pool.map { e -> (ClipEntry, Int) in
                let l = e.text.lowercased()
                return (e, q.keywords.filter { l.contains($0) }.count)
            }.filter { $0.1 > 0 }
            if !scored.isEmpty { pool = scored.sorted { ($0.1, $0.0.date) > ($1.1, $1.0.date) }.map(\.0) ; return Array(pool.prefix(limit)) }
        }
        return Array(pool.sorted { $0.date > $1.date }.prefix(limit))
    }

    public func answer(for utterance: String, now: Date = Date(), calendar: Calendar = .current) -> (title: String, body: String, spoken: String) {
        let found = recall(utterance, now: now, calendar: calendar)
        guard !found.isEmpty else {
            return ("Nothing found", "I don't have anything like that in my clipboard memory. I only remember text you copied while HeyKiki was running, and I never keep passwords or keys.",
                    "I can't find anything like that. I only remember text you copied while I was running.")
        }
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .full
        let lines = found.map { "• \($0.preview)  (\(f.localizedString(for: $0.date, relativeTo: now)))" }
        let first = found[0]
        let spoken = first.isLink ? "The most recent match is a link: \(first.text.replacingOccurrences(of: "https://", with: "").prefix(60))." : "The most recent match is: \(SystemHUD.clipPreview(first.text, limit: 80))."
        return ("What you copied", lines.joined(separator: "\n"), spoken)
    }
}

public struct ClipRecall: Equatable, Sendable {
    public var window: DateInterval?
    public var keywords: [String]
    public var wantsLink: Bool

    static let stop: Set<String> = ["what", "was", "that", "the", "a", "an", "i", "me", "my", "did", "do", "copy", "copied", "earlier", "today",
                                    "yesterday", "ago", "minutes", "minute", "hour", "hours", "last", "kiki", "hey", "please", "can", "you", "find",
                                    "show", "tell", "about", "from", "this", "morning", "afternoon", "evening", "text", "clipboard", "something", "thing", "one",
                                    "just", "recently", "again", "is", "it", "of", "to", "and", "for", "in", "on", "link", "url"]

    public static func parse(_ utterance: String, now: Date, calendar: Calendar = .current) -> ClipRecall {
        let u = utterance.lowercased()
        var window: DateInterval?
        let start = calendar.startOfDay(for: now)
        if let m = u.range(of: "(\\d{1,3}) ?(minutes?|mins?|hours?|hrs?) ago", options: .regularExpression) {
            let parts = u[m].split(separator: " ")
            let digits = u[m].prefix { $0.isNumber }
            let n = Double(digits) ?? 10
            let isHour = u[m].contains("h")
            _ = parts
            let secs = n * (isHour ? 3600 : 60)
            window = DateInterval(start: now.addingTimeInterval(-secs * 1.6 - 120), end: now)
        } else if u.contains("yesterday") {
            let y = calendar.date(byAdding: .day, value: -1, to: start) ?? start
            window = DateInterval(start: y, end: start)
        } else if u.contains("this morning") {
            window = DateInterval(start: start, end: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now)
        } else if u.contains("last hour") {
            window = DateInterval(start: now.addingTimeInterval(-3600), end: now)
        } else if u.contains("today") {
            window = DateInterval(start: start, end: now)
        }
        let words = u.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 && !stop.contains($0) && Int($0) == nil }
        let wantsLink = ["link", "url", "website", "page"].contains { u.contains($0) }
        return ClipRecall(window: window, keywords: words, wantsLink: wantsLink)
    }
}

// MARK: - Pro intents (spoken/typed requests that only Pro handles)

public enum ProIntent: Equatable, Sendable {
    case capture(QuickCapture)
    case recallClipboard(String)
    case draftReply(String)
    case mode(VoiceMode)
    case brief(BriefKind)
    case streak
    case promises
    case paste(PasteSource)
    case transform(TransformRequest)
    case copyLast
    case repeatLast
    /// Start a focus timer for N minutes (0 = stop). Part of the free app.
    case timer(minutes: Int)
    /// A standing rule Kiki understood ("when my battery hits 30%, tell me to plug in").
    case createRule(ParsedRule, source: String)
    /// Sounds like a rule but the keyword parser couldn't read it: ask the model.
    case ruleRequest(String)
    case listRules
    case deleteRule(String)
    case toggleRule(String, enabled: Bool)
    /// Do something on the Mac right now: music, volume, open an app or link, run a Shortcut.
    case control([RuleAction])

    /// Voice, rules, rewrite and memory stay Pro. Smart actions, capture, timers and music are Basic.
    public var requiresPro: Bool {
        switch self {
        case .timer, .copyLast, .repeatLast, .capture: return false
        case .control(let actions): return actions.contains { $0.requiresPro }
        default: return true
        }
    }

    public var feature: ProFeature {
        switch self {
        case .paste, .transform, .copyLast, .repeatLast: return .replies
        case .timer, .control: return .modes
        case .createRule, .ruleRequest, .listRules, .deleteRule, .toggleRule: return .modes
        case .capture: return .capture
        case .recallClipboard: return .clipboardMemory
        case .draftReply: return .replies
        case .mode: return .modes
        case .brief: return .briefs
        case .streak: return .coaching
        case .promises: return .meetingBriefs
        }
    }

    /// What to call it when it's locked, where the feature's own name would be wrong.
    public var lockName: String? {
        switch self {
        case .createRule, .ruleRequest, .listRules, .deleteRule, .toggleRule: return "Making your own rules"
        default: return nil
        }
    }

    public var title: String {
        switch self {
        case .capture(let c): return c.kind == .reminder ? "Add a reminder" : (c.kind == .note ? "Save a note" : "Remember a promise")
        case .recallClipboard: return "Find what you copied"
        case .draftReply: return "Draft a reply"
        case .mode(let m): return m == .normal ? "Back to normal" : "\(m.title) mode"
        case .brief(let k): return k == .morning ? "Morning brief" : "Daily recap"
        case .streak: return "Focus check-in"
        case .promises: return "Your promises"
        case .paste: return "Type it for you"
        case .transform(let t): return t.replace ? "Rewrite your text" : "Work on your text"
        case .copyLast: return "Copy that"
        case .repeatLast: return "Say that again"
        case .timer(let m): return m == 0 ? "Stop the timer" : "Start a \(m)-minute timer"
        case .createRule: return "Make a rule"
        case .ruleRequest: return "Make a rule"
        case .listRules: return "Your rules"
        case .deleteRule: return "Remove a rule"
        case .toggleRule(_, let on): return on ? "Turn a rule on" : "Turn a rule off"
        case .control: return "Do it on your Mac"
        }
    }
}

public enum ProIntentRouter {
    public static func route(_ utterance: String, now: Date = Date(), calendar: Calendar = .current) -> ProIntent? {
        let u = utterance.lowercased()
        func has(_ w: [String]) -> Bool { w.contains { u.contains($0) } }
        if let r = RuleCommands.manage(utterance) { return r }
        // First, so the words being searched for can't be read as a rule, a timer or a mode.
        if let b = BrowserCommandParser.parse(utterance) { return .control(b) }
        if !RuleCommands.isQuestion(utterance), RuleParser.looksLikeRule(utterance) {
            if let p = RuleParser.parse(utterance, now: now, calendar: calendar) { return .createRule(p, source: utterance) }
            return .ruleRequest(utterance)
        }
        if let m = TimerParser.minutes(utterance) { return .timer(minutes: m) }
        if LastOutputIntent.isCopyThat(utterance) { return .copyLast }
        if LastOutputIntent.isRepeat(utterance) { return .repeatLast }
        if let p = PasteParser.parse(utterance) { return .paste(p) }
        if let m = VoiceMode.match(u) { return .mode(m) }
        if has(["morning brief", "daily brief", "brief me", "what's my day", "whats my day", "what is my day", "plan my day",
                "give me morning brief", "give me a morning brief", "give me the morning brief",
                "morning briefing", "start my day", "tell me about my day", "morning rundown",
                "what's on my agenda today", "whats on my agenda today"]) { return .brief(.morning) }
        if case .brief(let kind) = BuiltInTalk.reply(for: utterance, now: now, calendar: calendar) { return .brief(kind) }
        if has(["recap", "end of day", "end-of-day", "how was my day", "wrap up my day"]) { return .brief(.recap) }
        if has(["my streak", "focus streak", "how focused", "how am i doing", "coach me"]) { return .streak }
        if has(["my promises", "what did i promise", "what have i promised", "open promises"]) { return .promises }
        if let c = QuickCapture.parse(utterance, now: now, calendar: calendar) { return .capture(c) }
        // "what link did I copy earlier": recall. "explain what I copied" / "diagnose the error I copied" stay free actions.
        let copyish = has(["copy", "copied", "clipboard"])
        let recallish = has(["earlier", "before", "yesterday", "this morning", " ago", "last hour", "what did i", "what was", "that link", "that thing",
                             "what link", "which link", "history", "memory", "find ", "remember", "just copied"])
        if copyish && recallish && !has(["explain", "diagnose", "summar", "what does", "mean", "error"]) { return .recallClipboard(utterance) }
        if let c = RuleCommands.control(utterance) { return .control(c) }
        if let t = TransformParser.parse(utterance) { return .transform(t) }
        if ReplyRequest.isDraftRequest(utterance) { return .draftReply(utterance) }
        return nil
    }
}
