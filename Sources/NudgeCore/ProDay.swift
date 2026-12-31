import Foundation

// MARK: - Focus log, streaks and coaching

public struct FocusEntry: Codable, Equatable, Sendable {
    public var end: Date
    public var minutes: Double
    public init(end: Date, minutes: Double) { self.end = end; self.minutes = minutes }
}

public struct FocusLog: Codable, Equatable, Sendable {
    public var entries: [FocusEntry] = []
    public init(entries: [FocusEntry] = []) { self.entries = entries }

    /// A session shorter than this does not count towards a streak.
    public static let minimumMinutes = 5.0

    public mutating func record(_ e: FocusEntry) {
        guard e.minutes >= 1 else { return }
        entries.append(e)
        if entries.count > 400 { entries.removeFirst(entries.count - 400) }
    }

    public func sessions(on day: Date, calendar: Calendar = .current) -> [FocusEntry] {
        entries.filter { calendar.isDate($0.end, inSameDayAs: day) }
    }

    public func minutes(on day: Date, calendar: Calendar = .current) -> Int {
        Int(sessions(on: day, calendar: calendar).reduce(0) { $0 + $1.minutes }.rounded())
    }

    func counts(on day: Date, calendar: Calendar) -> Bool {
        sessions(on: day, calendar: calendar).contains { $0.minutes >= Self.minimumMinutes }
    }

    /// Consecutive days with a counted session. Today may still be empty (the streak is alive until midnight).
    public func streak(now: Date = Date(), calendar: Calendar = .current) -> Int {
        var day = now
        if !counts(on: day, calendar: calendar) {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = y
        }
        var n = 0
        while counts(on: day, calendar: calendar) {
            n += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return n
    }

    public func bestStreak(calendar: Calendar = .current) -> Int {
        let days = Set(entries.filter { $0.minutes >= Self.minimumMinutes }.map { calendar.startOfDay(for: $0.end) }).sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in days {
            if let p = prev, calendar.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else { run = 1 }
            best = max(best, run); prev = d
        }
        return best
    }

    /// One short, honest coaching line.
    public func coaching(now: Date = Date(), calendar: Calendar = .current) -> String {
        let today = minutes(on: now, calendar: calendar)
        let s = streak(now: now, calendar: calendar)
        if today == 0 {
            return s > 0 ? "You're on a \(s)-day streak. One focus session today keeps it alive." : "No focus session yet today. Even 25 minutes is a good start."
        }
        if s >= 3 { return "\(today) focused minutes today, and a \(s)-day streak. Nice rhythm." }
        if today >= 90 { return "\(today) focused minutes today. That's a strong day. Take a proper break." }
        return "\(today) focused minutes today. One more session would make it a good day."
    }
}

// MARK: - Morning brief and end-of-day recap

public struct BriefInput: Sendable {
    public var now: Date
    public var name: String?
    /// Today's meetings (all of them; the composer decides what's still ahead).
    public var meetings: [MeetingCandidate]
    public var focusMinutesToday: Int
    public var focusSessionsToday: Int
    public var streak: Int
    public var openPromises: [String]
    public var clipsToday: Int
    /// False when Calendar access isn't allowed: the brief must not claim the calendar is clear.
    public var calendarKnown: Bool
    /// Upcoming reminder titles for today. Empty means none, unless `remindersKnown` is false.
    public var reminders: [String]
    public var remindersKnown: Bool
    /// A short weather line, when one could be read. Nil leaves weather out.
    public var weather: String?

    public init(now: Date, name: String? = nil, meetings: [MeetingCandidate] = [], focusMinutesToday: Int = 0,
                focusSessionsToday: Int = 0, streak: Int = 0, openPromises: [String] = [], clipsToday: Int = 0, calendarKnown: Bool = true,
                reminders: [String] = [], remindersKnown: Bool = true, weather: String? = nil) {
        self.now = now; self.name = name; self.meetings = meetings; self.focusMinutesToday = focusMinutesToday
        self.focusSessionsToday = focusSessionsToday; self.streak = streak; self.openPromises = openPromises; self.clipsToday = clipsToday
        self.calendarKnown = calendarKnown
        self.reminders = reminders; self.remindersKnown = remindersKnown; self.weather = weather
    }
}

public struct Brief: Equatable, Sendable {
    public var title: String
    /// What Kiki says aloud (a few short sentences).
    public var spoken: String
    /// The same content as a list for the result panel.
    public var bullets: [String]
    public var body: String { bullets.map { "• " + $0 }.joined(separator: "\n") }
}

public enum BriefComposer {
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func plural(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }

    private static func todays(_ i: BriefInput, calendar: Calendar) -> [MeetingCandidate] {
        i.meetings.filter { !$0.isAllDay && !$0.isCanceled && !$0.isDeclined && calendar.isDate($0.start, inSameDayAs: i.now) }
            .sorted { $0.start < $1.start }
    }

    public static func morning(_ i: BriefInput, calendar: Calendar = .current) -> Brief {
        let hour = calendar.component(.hour, from: i.now)
        let hi = KikiPersona.greeting(hour: hour) + ((i.name?.isEmpty == false) ? ", \(i.name!)." : ".")
        let ms = todays(i, calendar: calendar).filter { $0.end > i.now }
        var spoken = [hi]
        var bullets: [String] = []
        if let weather = i.weather?.trimmingCharacters(in: .whitespacesAndNewlines), !weather.isEmpty {
            spoken.append(weather.hasSuffix(".") ? weather : weather + ".")
            bullets.append(weather)
        }
        if let first = ms.first {
            let count = plural(ms.count, "meeting", "meetings")
            spoken.append("You have \(count) today. First up is \(first.title) at \(time(first.start)).")
            bullets.append("\(count) today · first: \(first.title) at \(time(first.start))")
            let gap = first.start.timeIntervalSince(i.now)
            if gap >= 45 * 60, gap <= 6 * 3600 {
                let mins = min(50, Int(gap / 60) - 5)
                spoken.append("Want a \(mins)-minute focus block before it?")
                bullets.append("Room for a \(mins)-minute focus block before \(first.title)")
            }
        } else if !i.calendarKnown {
            spoken.append("I can't see your calendar yet. Turn it on in HeyKiki settings and I'll plan around your meetings.")
            bullets.append("Calendar is off, so meetings aren't included")
        } else {
            spoken.append("No meetings today.")
            bullets.append("No meetings today")
        }
        if !i.remindersKnown {
            spoken.append("I can't see your reminders yet.")
            bullets.append("Reminders aren't included")
        } else if i.reminders.isEmpty {
            spoken.append("No reminders.")
            bullets.append("No reminders")
        } else {
            let list = i.reminders.prefix(3).joined(separator: "; ")
            spoken.append(i.reminders.count == 1 ? "You have 1 reminder: \(list)." : "You have \(i.reminders.count) reminders: \(list).")
            bullets.append("Reminders: \(list)")
        }
        if !i.openPromises.isEmpty {
            let p = i.openPromises.prefix(2).joined(separator: "; ")
            spoken.append("You also promised: \(p).")
            bullets.append("Open promises: \(p)")
        }
        if i.streak > 0 {
            spoken.append("You're on a \(i.streak)-day focus streak.")
            bullets.append("Focus streak: \(i.streak) day\(i.streak == 1 ? "" : "s")")
        }
        return Brief(title: "Morning brief", spoken: spoken.joined(separator: " "), bullets: bullets)
    }

    public static func recap(_ i: BriefInput, calendar: Calendar = .current) -> Brief {
        let held = todays(i, calendar: calendar).filter { $0.end <= i.now }
        let tomorrowFirst = i.meetings.filter { !$0.isAllDay && !$0.isCanceled && !$0.isDeclined && $0.start > i.now && !calendar.isDate($0.start, inSameDayAs: i.now) }
            .min { $0.start < $1.start }
        var spoken = ["That's a wrap" + ((i.name?.isEmpty == false) ? ", \(i.name!)." : ".")]
        var bullets: [String] = []
        if i.focusMinutesToday > 0 {
            spoken.append("You focused for \(i.focusMinutesToday) minutes across \(plural(i.focusSessionsToday, "session", "sessions")).")
            bullets.append("Focus: \(i.focusMinutesToday) min · \(plural(i.focusSessionsToday, "session", "sessions"))")
        } else {
            spoken.append("No focus sessions today, and that's okay.")
            bullets.append("Focus: no sessions today")
        }
        if !i.calendarKnown {
            bullets.append("Calendar is off, so meetings aren't included")
        } else if !held.isEmpty {
            spoken.append("You had \(plural(held.count, "meeting", "meetings")).")
            bullets.append("Meetings: \(held.count)")
        }
        if i.streak > 0 {
            spoken.append("Your streak is \(i.streak) day\(i.streak == 1 ? "" : "s").")
            bullets.append("Streak: \(i.streak) day\(i.streak == 1 ? "" : "s")")
        }
        if !i.openPromises.isEmpty {
            spoken.append("Still open: \(i.openPromises.prefix(2).joined(separator: "; ")).")
            bullets.append("Still open: \(i.openPromises.prefix(2).joined(separator: "; "))")
        }
        if let t = tomorrowFirst {
            spoken.append("Tomorrow starts with \(t.title) at \(time(t.start)).")
            bullets.append("Tomorrow: \(t.title) at \(time(t.start))")
        }
        spoken.append("Time to wind down.")
        return Brief(title: "Daily recap", spoken: spoken.joined(separator: " "), bullets: bullets)
    }

    /// When the day-brief auto-triggers (first launch/wake after 5am; recap after 6pm), once per day.
    public static func autoKind(now: Date, memory: KikiMemory, calendar: Calendar = .current) -> BriefKind? {
        let key = KikiMemory.dayKey(now, calendar: calendar)
        let hour = calendar.component(.hour, from: now)
        if (5..<12).contains(hour), memory.lastMorningBrief != key { return .morning }
        if (18..<24).contains(hour), memory.lastRecap != key { return .recap }
        return nil
    }
}

public enum BriefKind: String, Sendable { case morning, recap }

// MARK: - Voice modes

public enum VoiceMode: String, Codable, CaseIterable, Sendable {
    case normal, deepWork, windDown

    public var title: String {
        switch self { case .normal: return "Normal"; case .deepWork: return "Deep work"; case .windDown: return "Wind down" }
    }
    public var symbol: String {
        switch self { case .normal: return "sparkles"; case .deepWork: return "brain.head.profile"; case .windDown: return "moon.stars.fill" }
    }
    /// Deep work starts this long a focus block.
    public var focusMinutes: Int? { self == .deepWork ? 50 : nil }

    public var confirmation: String {
        switch self {
        case .normal: return "Back to normal. I'll speak up when something matters."
        case .deepWork: return "Deep work on. Fifty minutes, and I'll only interrupt for meetings."
        case .windDown: return "Winding down. I'll stay quiet from here."
        }
    }

    /// Phrases that switch modes.
    public static func match(_ utterance: String) -> VoiceMode? {
        let u = utterance.lowercased()
        let squashed = u.filter { $0.isLetter }   // "deep-work", "deep  work" and speech-to-text variants like "deepwork"
        if ["deep work", "focus mode", "do not disturb", "don't disturb", "dont disturb", "heads down", "quiet mode", "work mode"].contains(where: u.contains)
            || ["deepwork", "focusmode", "donotdisturb"].contains(where: squashed.contains) { return .deepWork }
        if ["wind down", "winding down", "wrap up the day", "i'm done for the day", "call it a day"].contains(where: u.contains) { return .windDown }
        if ["normal mode", "back to normal", "end deep work", "stop deep work", "exit focus"].contains(where: u.contains) { return .normal }
        return nil
    }
}

// MARK: - Spoken alerts

public enum AlertCategory: String, Sendable { case meeting, timer, battery, download, other }

public enum SpokenAlert {
    public static func category(of n: IslandNotice) -> AlertCategory {
        if n.id.hasPrefix("calendar") { return .meeting }
        if n.id == "battery" { return .battery }
        if n.title == "Focus session complete" || n.title == "Break's over" { return .timer }
        if n.symbol == "arrow.down.circle.fill" { return .download }
        return .other
    }

    /// What Kiki says for a notice, or nil when it isn't worth speaking.
    public static func phrase(for n: IslandNotice, now: Date = Date()) -> String? {
        switch category(of: n) {
        case .meeting:
            if n.id.hasSuffix(".start") { return "\(n.title) is starting now." }
            guard !n.title.isEmpty else { return nil }
            if let at = n.countdownTo {
                let mins = max(1, Int((at.timeIntervalSince(now) / 60).rounded()))
                return "Heads up. \(n.title) starts in \(mins) minute\(mins == 1 ? "" : "s")."
            }
            return "Heads up. \(n.title) is coming up."
        case .timer:
            return n.title == "Break's over" ? "Break's over. Ready when you are." : "Nice. Your focus session is done. Take a break."
        case .battery:
            guard n.title == "Low battery" else { return nil }
            return n.accessory.isEmpty ? "Your battery is low. Plug in soon." : "Your battery is at \(n.accessory). Plug in soon."
        case .download:
            return "\(n.title) finished downloading."
        case .other:
            return nil
        }
    }

    /// Deep work only lets meetings through; wind down is silent; normal speaks the enabled categories.
    public static func shouldSpeak(_ c: AlertCategory, mode: VoiceMode, enabled: Bool) -> Bool {
        guard enabled, c != .other else { return false }
        switch mode {
        case .normal: return true
        case .deepWork: return c == .meeting
        case .windDown: return false
        }
    }
}

// MARK: - Pre-meeting brief

public enum MeetingBrief {
    public static func compose(_ m: MeetingCandidate, now: Date, openPromises: [String]) -> String {
        let mins = max(0, Int((m.start.timeIntervalSince(now) / 60).rounded()))
        var s = mins <= 0 ? "\(m.title) is starting now" : "\(m.title) starts in \(mins) minute\(mins == 1 ? "" : "s")"
        let len = Int((m.end.timeIntervalSince(m.start) / 60).rounded())
        if len > 0 { s += ", \(len) minutes long" }
        if let svc = m.service { s += ", on \(svc)" }
        s += "."
        if !openPromises.isEmpty { s += " Before you go in, you promised: \(openPromises.prefix(2).joined(separator: "; "))." }
        return s
    }
}
