import Foundation

// MARK: - Calendar events ("put lunch with Sam on Thursday at 1")

/// An event to add to Calendar on this Mac, read from what the user said. Added only after the Allow card.
public struct EventRequest: Equatable, Sendable {
    public var title: String
    public var start: Date
    public var duration: TimeInterval
    public var allDay: Bool
    /// The calendar they named ("my Work calendar"); nil means the default one.
    public var calendarName: String?
    public var notes: String?

    public static let defaultDuration: TimeInterval = 3600

    public init(title: String, start: Date, duration: TimeInterval = EventRequest.defaultDuration, allDay: Bool = false,
                calendarName: String? = nil, notes: String? = nil) {
        self.title = title; self.start = start; self.duration = duration; self.allDay = allDay
        self.calendarName = calendarName; self.notes = notes
    }

    public var end: Date { allDay ? start.addingTimeInterval(86_400) : start.addingTimeInterval(duration) }

    private static let verbs = #"^(please |can you |could you |kiki,? )*(put|add|schedule|create|book|block out|block|make|set up|pencil in|stick|plan)\b"#
    private static let eventWords = #"\b(calendar|event|meeting|appointment|call|lunch|dinner|breakfast|coffee|drinks|catch ?up|standup|stand-up|sync|interview|session|class|party|date)\b"#

    public static func parse(_ utterance: String, now: Date = Date(), calendar: Calendar = .current) -> EventRequest? {
        var u = utterance.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?")))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: [.regularExpression, .caseInsensitive])
        let lower = u.lowercased()
        guard u.count <= 240, has(lower, verbs), has(lower, eventWords) else { return nil }
        // Reminders, notes, timers and rules have their own paths.
        if has(lower, #"\b(remind|reminder|reminders|note|notes app|timer|alarm|every|each|whenever|rule|to-?do|list|playlist|queue|cart|basket|tab|bookmark)\b"#) && !has(lower, #"\bnotes?:"#) { return nil }

        var notes: String?
        if let m = first(u, #"[,;]?\s*(?:with (?:the )?)?notes?\s*[:\-]?\s+(?:saying\s+)?(.+)$"#) {
            notes = m.1.trimmingCharacters(in: .whitespaces); u = m.0
        }
        var calendarName: String?
        if let m = first(u, #"\s+(?:to|in|on|into)\s+(?:my |the )?([\p{L}\d][\p{L}\d' &-]{0,30}?\s+)?calendar\b"#) {
            let name = m.1.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !["my", "the", "a"].contains(name.lowercased()) { calendarName = name }
            u = m.0
        }
        var duration = defaultDuration
        if let (rest, d) = takeDuration(u) { duration = d; u = rest }
        let timed = has(u.lowercased(), #"\bat\s+\d|\b\d{1,2}(:\d{2})?\s*(am|pm|a\.m\.|p\.m\.)|\b(tonight|this (morning|afternoon|evening)|(morning|afternoon|evening|night)\b)"#)
        let (date, rest) = NaturalDate.extract(from: u, now: now, calendar: calendar)
        guard var start = date else { return nil }
        if !timed { start = calendar.startOfDay(for: start) }
        var title = rest.replacingOccurrences(of: verbs, with: "", options: [.regularExpression, .caseInsensitive])
        title = title.replacingOccurrences(of: #"^\s*(in |on |to )?(my |the )?(calendar\s*)?[:\-]?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        title = title.replacingOccurrences(of: #"^(an? |the )?(new )?(event|calendar event|entry)( for| called| named|:)?\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        title = title.replacingOccurrences(of: #"^(an? |the )(?=(meeting|appointment|call|lunch|dinner|breakfast|coffee|catch ?up|interview)\b)"#, with: "", options: [.regularExpression, .caseInsensitive])
        title = title.replacingOccurrences(of: #"\s+(in|on|to|into) (my |the )?calendar$"#, with: "", options: [.regularExpression, .caseInsensitive])
        title = title.replacingOccurrences(of: #"\s+(on|at|for|from)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-\"“”"))
        if title.isEmpty || ["event", "an event", "a meeting", "meeting", "something"].contains(title.lowercased()) {
            title = has(lower, #"\bmeeting\b"#) ? "Meeting" : "Event"
        }
        guard title.count <= 120 else { return nil }
        return EventRequest(title: title.capitalizedFirst, start: start, duration: timed ? duration : 86_400, allDay: !timed,
                            calendarName: calendarName, notes: notes.flatMap { $0.isEmpty ? nil : String($0.prefix(1000)) })
    }

    /// "for 30 minutes", "for an hour and a half", "for 2 hours": the length, and the sentence without it.
    public static func takeDuration(_ text: String) -> (String, TimeInterval)? {
        let words: [String: Double] = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "ten": 10, "fifteen": 15,
                                       "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45, "forty five": 45, "ninety": 90, "half an": 0.5, "half a": 0.5]
        let pattern = #"\s+for\s+(\d+(?:\.\d+)?|half an|half a|an|a|one|two|three|four|five|ten|fifteen|twenty|thirty|forty-five|forty five|forty|ninety)\s+(hours?|hrs?|h|minutes?|mins?|m)( and a half)?\b"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let nr = Range(m.range(at: 1), in: text), let ur = Range(m.range(at: 2), in: text), let whole = Range(m.range, in: text) else { return nil }
        let n = String(text[nr]).lowercased()
        guard var amount = Double(n) ?? words[n] else { return nil }
        if Range(m.range(at: 3), in: text) != nil { amount += 0.5 }
        let unit = text[ur].lowercased()
        let seconds = unit.hasPrefix("h") ? amount * 3600 : amount * 60
        guard seconds >= 60, seconds <= 24 * 3600 else { return nil }
        var rest = text; rest.removeSubrange(whole)
        return (rest, seconds)
    }

    /// The rows on the Allow card.
    public func summaryLines(calendar: Calendar = .current, locale: Locale = .current, calendarTitle: String? = nil) -> [String] {
        var lines = ["Event: \(title)", "When: \(whenText(calendar: calendar, locale: locale))"]
        if !allDay { lines.append("Length: \(Self.lengthText(duration))") }
        if let c = calendarTitle ?? calendarName { lines.append("Calendar: \(c)") }
        if let notes { lines.append("Notes: \(notes)") }
        return lines
    }

    public func whenText(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let day = DateFormatter()
        day.calendar = calendar; day.locale = locale; day.timeZone = calendar.timeZone
        day.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        if allDay { return day.string(from: start) + ", all day" }
        let time = DateFormatter()
        time.calendar = calendar; time.locale = locale; time.timeZone = calendar.timeZone
        time.timeStyle = .short; time.dateStyle = .none
        return "\(day.string(from: start)), \(time.string(from: start)) – \(time.string(from: end))"
    }

    public static func lengthText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) minutes" }
        let h = minutes / 60, m = minutes % 60
        let hours = h == 1 ? "1 hour" : "\(h) hours"
        return m == 0 ? hours : "\(hours) \(m) minutes"
    }

    /// What Kiki says once it's in the calendar.
    public func spokenConfirmation(calendar: Calendar = .current, locale: Locale = .current) -> String {
        "Done. \(title) is in your calendar for \(whenText(calendar: calendar, locale: locale).replacingOccurrences(of: " – ", with: " to "))."
    }

    private static func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    /// The first match's group 1, and the text without the whole match.
    private static func first(_ text: String, _ pattern: String) -> (String, String)? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let whole = Range(m.range, in: text) else { return nil }
        let g = Range(m.range(at: 1), in: text).map { String(text[$0]) } ?? ""
        var rest = text; rest.removeSubrange(whole)
        return (rest, g)
    }
}

// MARK: - Mail ("draft an email to sam@example.com saying I'll be late")

/// A message for Mail on this Mac. Kiki only ever leaves a draft window open; sending happens only when the user asked
/// to send, after the Allow card.
public struct MailRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A new message to these people (addresses, or names to look up).
        case new(to: [String])
        /// A reply to the message selected in Mail.
        case reply
    }
    public var kind: Kind
    public var subject: String?
    /// What it should say, in the user's words ("I'll be 10 minutes late").
    public var instruction: String?
    /// They asked to send it, not just draft it.
    public var send: Bool

    public init(kind: Kind, subject: String? = nil, instruction: String? = nil, send: Bool = false) {
        self.kind = kind; self.subject = subject; self.instruction = instruction; self.send = send
    }

    private static let mailWord = #"\b(e-?mail|mail)\b"#

    public static func parse(_ utterance: String) -> MailRequest? {
        let u = utterance.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!")))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"^((please|can you|could you|would you|will you) )+"#, with: "", options: [.regularExpression, .caseInsensitive])
        let lower = u.lowercased()
        guard u.count <= 600, has(lower, mailWord), !has(lower, #"\b(voicemail|gmail\.com is|what|which|how many|did i|have i|unread|summar|explain|read (my|the|this))\b"#) || has(lower, #"@"#) else { return nil }
        let send = has(lower, #"^(send|and send)\b|\b(and|then) send( it)?\b"#) && !has(lower, #"\b(don't|do not|never|without) send"#)
        let instruction = ReplyRequest.instruction(from: u)
        // A reply to the message selected in Mail: "reply to this email saying …", "draft a reply to this mail".
        if has(lower, #"^((draft|write|send|compose|prepare) (me )?(a |an )?)?(reply|response|respond|answer)\b.*\b(this|that|the|selected|last|latest)( e-?mail| mail| message in mail)\b"#)
            || has(lower, #"^(draft |write |send )?(a )?(reply|response) in (apple )?mail\b"#) {
            return MailRequest(kind: .reply, subject: nil, instruction: instruction, send: send)
        }
        // A new message: needs someone to send it to, or Mail named as the place.
        let verb = #"^(and )?(draft|write|compose|start|prepare|send|create|make|open|put together)( me| up)?( a| an| the)?( new| quick| short)?( e-?mail| mail)( message)?\b"#
        let emailVerb = #"^e-?mail\s+(?!(address|account|app|me\b))"#
        guard has(lower, verb) || has(lower, emailVerb) else { return nil }
        var rest = u.replacingOccurrences(of: verb, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: emailVerb, with: "to ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"^\s*(in|with|using) (apple )?mail( app)?\b"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        // The body ("saying …") goes first, so names inside it aren't read as recipients.
        if let r = rest.range(of: #"\s*,?\s*\b(saying|that says|which says|to say|telling (him|her|them)|tell (him|her|them)|with the message|asking)\b.*$"#, options: [.regularExpression, .caseInsensitive]) {
            rest.removeSubrange(r)
        } else if let r = rest.range(of: #"\s*:\s*.*$"#, options: .regularExpression) { rest.removeSubrange(r) }
        var subject: String?
        if let r = rest.range(of: #"\s*\b(about|regarding|re|with (the )?subject|subject)\b:?\s+(.+)$"#, options: [.regularExpression, .caseInsensitive]) {
            subject = String(rest[r]).replacingOccurrences(of: #"^\s*\b(about|regarding|re|with (the )?subject|subject)\b:?\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,.\"“”"))
            rest.removeSubrange(r)
        }
        rest = rest.replacingOccurrences(of: #"\s+(in|with|using) (apple )?mail( app)?\b"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+and send( it)?$"#, with: "", options: [.regularExpression, .caseInsensitive])
        var to: [String] = []
        if let r = rest.range(of: #"^\s*(to|for)\s+(.+)$"#, options: [.regularExpression, .caseInsensitive]) {
            let list = String(rest[r]).replacingOccurrences(of: #"^\s*(to|for)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            to = list.components(separatedBy: CharacterSet(charactersIn: ",;"))
                .flatMap { $0.components(separatedBy: " and ") }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”.")) }
                .map { $0.replacingOccurrences(of: #"^(my |the )"#, with: "", options: [.regularExpression, .caseInsensitive]) }
                .flatMap { name -> [String] in
                    // "to my boss to take leave": the words after the second "to" are the topic, not the person.
                    guard let cut = name.range(of: #"\s+to\s+"#, options: [.regularExpression, .caseInsensitive]) else { return [name] }
                    let person = String(name[..<cut.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let topic = String(name[cut.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if subject == nil, !topic.isEmpty { subject = topic }
                    return person.isEmpty ? [] : [person]
                }
                .filter { !$0.isEmpty && $0.count <= 80 }
        }
        let namesMail = has(lower, #"\b(in|with|using) (apple )?mail\b|\bmail app\b"#)
        guard !to.isEmpty || namesMail else { return nil }
        if let s = subject, s.isEmpty || s.count > 150 { subject = nil }
        return MailRequest(kind: .new(to: Array(to.prefix(10))), subject: subject?.capitalizedFirst, instruction: instruction, send: send)
    }

    public static func isAddress(_ s: String) -> Bool {
        s.range(of: #"^[A-Z0-9._%+'-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// An AppleScript string literal's inside.
    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Right after Mail starts it hasn't loaded its accounts yet, and then `count of accounts` throws instead of
    /// returning 0. Wait a few seconds for Mail to answer before deciding there is no account.
    private static let accountCheck = """
            repeat 40 times
                try
                    if (count of accounts) is 0 then return "NOACCOUNT"
                    exit repeat
                on error
                    delay 0.1
                end try
            end repeat
    """

    /// Opens a new message window in Mail with the draft in it. Never sends.
    public static func newDraftScript(to addresses: [String], subject: String, body: String) -> String {
        let recipients = addresses.filter(isAddress).map {
            "        make new to recipient at end of to recipients with properties {address:\"\(escape($0))\"}"
        }.joined(separator: "\n")
        return """
        tell application id "com.apple.mail"
        \(accountCheck)
            set m to make new outgoing message with properties {subject:"\(escape(subject))", content:"\(escape(body))", visible:true}
            tell m
        \(recipients)
            end tell
            activate
            return "OK"
        end tell
        """
    }

    /// Opens Mail's reply to the selected message, with the draft above the quoted text. Never sends.
    public static func replyDraftScript(body: String) -> String {
        """
        tell application id "com.apple.mail"
        \(accountCheck)
            set sel to selection
            if (count of sel) is 0 then return "NOSELECTION"
            set r to reply (item 1 of sel) with opening window
            delay 0.5
            set content of r to "\(escape(body))" & return & return & (content of r)
            activate
            return "OK"
        end tell
        """
    }

    /// The selected message, for writing the reply: sender, subject and text.
    public static let selectedMessageScript = """
    tell application id "com.apple.mail"
    \(accountCheck)
        set sel to selection
        if (count of sel) is 0 then return "NOSELECTION"
        set m to item 1 of sel
        return "FROM:" & (sender of m) & linefeed & "SUBJECT:" & (subject of m) & linefeed & (content of m)
    end tell
    """

    /// What identifies the draft Kiki opened: Mail gives a new draft no id it keeps, so it is found by its subject, its
    /// recipients and how its text starts. Anything else in Mail is never touched.
    public struct DraftMark: Equatable, Sendable {
        public var subject: String
        public var to: [String]
        public var bodyStart: String
        public init(subject: String, to: [String], body: String) {
            self.subject = subject; self.to = to.filter(MailRequest.isAddress)
            bodyStart = String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        }
    }

    /// Finds exactly one draft matching `mark` and runs `action` on it ("send d", "close d saving no").
    static func onDraft(_ mark: DraftMark, _ action: String, every: Bool = false) -> String {
        let to = mark.to.map { "\"\(escape($0))\"" }.joined(separator: ", ")
        return """
        tell application id "com.apple.mail"
            set hits to {}
            repeat with d in outgoing messages
                if (subject of d as text) is "\(escape(mark.subject))" and (content of d as text) contains "\(escape(mark.bodyStart))" then
                    set addrs to {}
                    repeat with r in to recipients of d
                        set end of addrs to (address of r as text)
                    end repeat
                    if addrs is {\(to)} then set end of hits to d
                end if
            end repeat
            if (count of hits) is 0 then return "NODRAFT"
            \(every ? "repeat with d in hits\n            \(action)\n        end repeat\n        return \"OK:\" & (count of hits)" : "if (count of hits) > 1 then return \"AMBIGUOUS\"\n        set d to item 1 of hits\n        \(action)\n        return \"OK\"")
        end tell
        """
    }

    /// Sends Kiki's draft, only after the Allow card.
    public static func sendDraftScript(_ mark: DraftMark) -> String { onDraft(mark, "send d") }

    /// Closes Kiki's draft without saving it (developer clean-up after a check).
    public static func discardDraftScript(_ mark: DraftMark, every: Bool = false) -> String { onDraft(mark, "close d saving no", every: every) }

    public static func failure(_ output: String) -> String? {
        switch output.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "NOACCOUNT": return "Mail isn't set up on this Mac yet. Add an account in Mail, then ask again."
        case "NOSELECTION": return "Select the email you want to answer in Mail first, then ask again."
        case "NODRAFT": return "The draft isn't open in Mail any more, so nothing was sent."
        case "AMBIGUOUS": return "More than one draft in Mail looks like this one, so I didn't send any. Send it from Mail."
        default: return nil
        }
    }

    private static func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
}
