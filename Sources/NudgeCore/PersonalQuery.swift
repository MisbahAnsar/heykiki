import Foundation

/// Questions about the person's own things on this Mac (battery, calendar, Kiki's reminders and notes), answered from
/// the Mac itself before the request reaches the model. The chat model has no tool that reads these, so without this
/// it says it can't see them, or picks the "what is in front" tool and answers "You're in <app>."
public enum PersonalQuery: Equatable, Sendable {
    case battery
    /// Day offset from today: 0 today, 1 tomorrow.
    case calendar(dayOffset: Int)
    case nextMeeting
    case reminders
    case notes

    public static func parse(_ utterance: String) -> PersonalQuery? {
        var u = utterance.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[?!.,]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        u = u.replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
        u = u.replacingOccurrences(of: #"^(please |can you |could you |tell me |show me )+"#, with: "", options: .regularExpression)
        u = u.replacingOccurrences(of: #"\s+(please|kiki|right now|now)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, u.count <= 120 else { return nil }

        if matches(u, #"^(what('s| is|s)? ?(my |the )?(mac('s)? |macbook('s)? )?(battery|charge)( level| percentage| percent| status)?|how much (battery|charge)( do i have| is left| have i got)?( left)?|(battery|charge) (level|percentage|status)|how('s| is) (my |the )?battery( doing)?)$"#) {
            return .battery
        }
        if matches(u, #"^(when('s| is)|what('s| is)) (my |the )?next (meeting|event|appointment|call)$"#) {
            return .nextMeeting
        }
        let ask = #"^(what|which|do i have|have i got|any|list|show|read)\b"#
        if matches(u, ask), matches(u, #"\b(calendar|schedule|meetings?|events?|appointments?|agenda)\b"#),
           !matches(u, #"\b(add|create|put|delete|remove|cancel|open|set up)\b"#),
           !matches(u, #"^(what|which) (is|are) (a|an|the best) "#) {
            if matches(u, #"\btomorrow\b"#) { return .calendar(dayOffset: 1) }
            if matches(u, #"\b(yesterday|next week|this week|last week|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#) { return nil }
            return .calendar(dayOffset: 0)
        }
        if matches(u, #"^(what are|what's|whats|what is|list|show|read|do i have|any|which are)\b.*\breminders\b.*$|^my reminders$"#),
           !matches(u, #"\b(cancel|delete|remove|clear|set|add|create|remind me)\b"#) {
            return .reminders
        }
        if matches(u, #"^(what are|what's|whats|what is|list|show|read)\b.*\bnotes\b.*$|^my (recent |saved )?notes$|^what did i (save|note|write down)$"#),
           !matches(u, #"\b(delete|remove|clear|save|write|take|make|apple notes|open)\b"#) {
            return .notes
        }
        return nil
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    // MARK: Answers

    public static func batteryAnswer(_ b: BatterySnapshot?) -> String {
        guard let b else { return "I couldn't read the battery level on this Mac." }
        if b.isCharging { return "Your battery is at \(b.percent)% and charging." }
        if b.onAC { return "Your battery is at \(b.percent)% and plugged in." }
        return "Your battery is at \(b.percent)%."
    }

    /// `events` are the meetings read for that day.
    public static func calendarAnswer(_ events: [MeetingCandidate], dayOffset: Int, now: Date = Date(), calendar: Calendar = .current) -> String {
        let day = calendar.date(byAdding: .day, value: dayOffset, to: now) ?? now
        let label = dayOffset == 1 ? "tomorrow" : "today"
        let list = events.filter { !$0.isCanceled && !$0.isDeclined && calendar.isDate($0.start, inSameDayAs: day) && (dayOffset != 0 || $0.end > now || $0.isAllDay) }
            .sorted { $0.start < $1.start }
        guard !list.isEmpty else { return dayOffset == 0 ? "Nothing else is on your calendar today." : "Nothing is on your calendar tomorrow." }
        let parts = list.prefix(6).map { describe($0) }
        let more = list.count > 6 ? ", and \(list.count - 6) more" : ""
        let head = list.count == 1 ? "You have 1 thing on your calendar \(label): " : "You have \(list.count) things on your calendar \(label): "
        return head + parts.joined(separator: "; ") + more + "."
    }

    public static func nextMeetingAnswer(_ events: [MeetingCandidate], now: Date = Date(), calendar: Calendar = .current) -> String {
        let upcoming = events.filter { !$0.isAllDay && !$0.isCanceled && !$0.isDeclined && $0.end > now }.sorted { $0.start < $1.start }
        guard let m = upcoming.first else { return "You have no more meetings coming up today or tomorrow." }
        if m.start <= now { return "Your next meeting is \(m.title), happening now." }
        // Day words are relative to `now`, not the wall clock, so callers (and tests) that pass a fixed `now` stay correct.
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let dayWord = calendar.isDate(m.start, inSameDayAs: now) ? "today " : (calendar.isDate(m.start, inSameDayAs: tomorrow) ? "tomorrow " : "")
        return "Your next meeting is \(m.title), \(dayWord)at \(time(m.start))."
    }

    private static func describe(_ m: MeetingCandidate) -> String {
        m.isAllDay ? "\(m.title) (all day)" : "\(m.title) at \(time(m.start))"
    }

    private static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    public static func remindersAnswer(_ reminders: [ScheduledReminder], now: Date = Date()) -> String {
        let open = reminders.filter { !$0.fired && $0.due > now.addingTimeInterval(-ScheduledReminder.lateLimit) }.sorted { $0.due < $1.due }
        guard !open.isEmpty else { return "You don't have any reminders coming up." }
        let parts = open.prefix(5).map { "\($0.title) (\($0.due.formatted(date: .abbreviated, time: .shortened)))" }
        let more = open.count > 5 ? ", and \(open.count - 5) more" : ""
        return (open.count == 1 ? "You have 1 reminder: " : "You have \(open.count) reminders: ") + parts.joined(separator: "; ") + more + "."
    }

    public static func notesAnswer(_ items: [SavedItem]) -> String {
        let notes = items.filter { $0.kind == .note }.sorted { $0.createdAt > $1.createdAt }
        guard !notes.isEmpty else { return "You don't have any saved notes yet." }
        let parts = notes.prefix(5).map { $0.title }
        let more = notes.count > 5 ? ", and \(notes.count - 5) more" : ""
        return (notes.count == 1 ? "You have 1 saved note: " : "Your recent notes: ") + parts.joined(separator: "; ") + more + "."
    }
}
