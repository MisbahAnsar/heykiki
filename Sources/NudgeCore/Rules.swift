import Foundation

// MARK: - Kiki Rules: "say a rule once and the notch does it forever"
//
// A rule is a trigger (something the app already sees: battery, AirPods, a download, a meeting, a time of day…)
// plus a short list of safe actions (a notice, Kiki speaking, music controls, a timer…). Rules are plain data,
// validated here; nothing in a rule can run code or shell commands.

public struct RuleSchedule: Codable, Equatable, Sendable {
    /// Calendar weekdays (1 = Sunday … 7 = Saturday). Empty = every day.
    public var days: [Int]
    public var hour: Int
    public var minute: Int
    /// For "every 30 minutes" (at least 5). When set, hour/minute are ignored.
    public var everyMinutes: Int?

    public init(days: [Int] = [], hour: Int = 9, minute: Int = 0, everyMinutes: Int? = nil) {
        self.days = days; self.hour = hour; self.minute = minute; self.everyMinutes = everyMinutes
    }

    public static let weekdays = [2, 3, 4, 5, 6]
    public static let weekend = [1, 7]

    /// The next time this schedule fires strictly after `date`.
    public func nextFire(after date: Date, calendar: Calendar = .current) -> Date? {
        if let n = everyMinutes {
            return date.addingTimeInterval(TimeInterval(max(5, n)) * 60)
        }
        var comps = DateComponents(); comps.hour = hour; comps.minute = minute; comps.second = 0
        var cursor = date
        for _ in 0..<8 {   // today and the next week is always enough
            guard let t = calendar.nextDate(after: cursor, matching: comps, matchingPolicy: .nextTime) else { return nil }
            if days.isEmpty || days.contains(calendar.component(.weekday, from: t)) { return t }
            cursor = t
        }
        return nil
    }
}

public enum RuleTrigger: Codable, Equatable, Sendable {
    /// Battery drops to this percent or lower (while not charging).
    case batteryBelow(Int)
    case chargerConnected
    case chargerDisconnected
    /// A Bluetooth device connects or disconnects. `nameContains == nil` means any device.
    case bluetooth(connected: Bool, nameContains: String?)
    /// A download finishes: by file extension ("dmg") and/or part of the name.
    case download(ext: String?, nameContains: String?)
    /// N minutes before a meeting starts (0 = when it starts).
    case calendar(minutesBefore: Int)
    case timerFinished
    case appOpened(String)
    case wake
    case time(RuleSchedule)
}

public enum RuleMedia: String, Codable, Sendable { case play, pause, next, previous }

public enum RuleAction: Codable, Equatable, Sendable {
    case notify(String)
    case speak(String)
    case media(RuleMedia)
    /// 0–100 sets the output volume; nil mutes.
    case volume(Int?)
    case startTimer(Int)
    case openApp(String)
    /// Asks the app to quit. It does not force-quit, so a save dialog can still appear.
    case quitApp(String)
    case openURL(String)
    case runShortcut(String)
    case mode(VoiceMode)
    case brief(BriefKind)
    /// Play a named song, album or artist in Spotify (default) or Apple Music. One-off commands and rules.
    case playMusic(String, app: String?)
    /// Types text into the app in front (one-off voice commands only, never rules).
    case typeText(String)
    /// Opens a website in a browser: switches to the tab if it is already open, else opens a new tab. browser nil = the default one.
    case openSite(String, browser: String?)
    /// Presses a key in the app in front: "return" (send), "cmd+l" (address bar). One-off commands only.
    case pressKey(String)
    /// Searches the web in a new browser tab. site nil = Google, "youtube" = YouTube. browser nil = the one in front, else the default.
    case webSearch(String, site: String?, browser: String?)
    /// Opens a new browser tab, empty or on a website. Unlike openSite it never reuses a tab that is already open.
    case newTab(site: String?, browser: String?)

    /// Needs Pro (the rest is part of the free app: notices, music, volume, timers).
    public var requiresPro: Bool {
        switch self {
        case .runShortcut, .mode, .brief, .speak, .typeText, .pressKey: return true
        case .notify, .media, .volume, .startTimer, .playMusic, .openApp, .quitApp, .openURL, .openSite, .webSearch, .newTab: return false
        }
    }

    /// Starts music, or carries it on. Kiki doesn't keep listening for a follow-up after one of these: opening the
    /// microphone again would pause the music you just asked for.
    public var startsMusic: Bool {
        switch self {
        case .media(let m): return m != .pause
        case .playMusic: return true
        default: return false
        }
    }

    /// Anything that can launch something outside HeyKiki: shown prominently when a rule is saved.
    public var leavesHeyKiki: Bool {
        switch self { case .openApp, .quitApp, .openURL, .runShortcut, .typeText, .pressKey, .playMusic, .openSite, .webSearch, .newTab: return true; default: return false }
    }
}

extension BriefKind: Codable {}

public struct KikiRule: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var trigger: RuleTrigger
    public var actions: [RuleAction]
    public var enabled: Bool
    public var createdAt: Date
    /// What the user said when making it.
    public var source: String
    public var fireCount: Int
    public var lastFired: Date?

    public init(id: String = UUID().uuidString, trigger: RuleTrigger, actions: [RuleAction], enabled: Bool = true, createdAt: Date = Date(),
                source: String = "", fireCount: Int = 0, lastFired: Date? = nil) {
        self.id = id; self.trigger = trigger; self.actions = actions; self.enabled = enabled; self.createdAt = createdAt
        self.source = source; self.fireCount = fireCount; self.lastFired = lastFired
    }

    public var description: String { RuleDescriber.sentence(self) }
    public var requiresPro: Bool { actions.contains { $0.requiresPro } }
}

// MARK: - Events the app feeds in

public enum RuleEvent: Equatable, Sendable {
    case battery(percent: Int, previousPercent: Int?, onAC: Bool, previousOnAC: Bool?)
    case bluetooth(name: String, connected: Bool)
    case download(filename: String)
    case meetingSoon(title: String, minutesBefore: Int)
    case timerFinished
    case appOpened(name: String, bundleID: String?)
    case wake
    case time(ruleID: String)
}

public enum RuleMatcher {
    public static func matches(_ t: RuleTrigger, _ e: RuleEvent) -> Bool {
        switch (t, e) {
        case (.batteryBelow(let n), .battery(let p, let prev, let onAC, _)):
            // Only when it crosses the line downward on battery power (not every percent below it).
            guard !onAC, p <= n else { return false }
            guard let prev else { return false }
            return prev > n
        case (.chargerConnected, .battery(_, _, let onAC, let prevAC)): return onAC && prevAC == false
        case (.chargerDisconnected, .battery(_, _, let onAC, let prevAC)): return !onAC && prevAC == true
        case (.bluetooth(let c, let name), .bluetooth(let n, let connected)):
            guard c == connected else { return false }
            guard let name, !name.isEmpty else { return true }
            return fold(n).contains(fold(name))
        case (.download(let ext, let part), .download(let file)):
            let f = file.lowercased()
            if let ext, !ext.isEmpty, !f.hasSuffix("." + ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))) { return false }
            if let part, !part.isEmpty, !fold(file).contains(fold(part)) { return false }
            return true
        case (.calendar(let m), .meetingSoon(_, let minutes)): return m == minutes
        case (.timerFinished, .timerFinished): return true
        case (.appOpened(let a), .appOpened(let name, let bundle)):
            return fold(name).contains(fold(a)) || fold(a).contains(fold(name)) || (bundle.map { fold($0).contains(fold(a)) } ?? false)
        case (.wake, .wake): return true
        case (.time, .time): return true   // matched by rule id
        default: return false
        }
    }

    static func fold(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
}

/// Stops a runaway rule (for example one that triggers itself): a minimum gap between fires and an hourly cap.
public enum RuleLimiter {
    public static let minimumGap: TimeInterval = 20
    public static let maxPerHour = 30

    public static func allow(lastFired: Date?, recentFires: [Date], now: Date) -> Bool {
        if let last = lastFired, now.timeIntervalSince(last) < minimumGap { return false }
        return recentFires.filter { now.timeIntervalSince($0) < 3600 }.count < maxPerHour
    }
}

// MARK: - Plain-English description

public enum RuleDescriber {
    static func dayWords(_ days: [Int]) -> String {
        if days.isEmpty { return "every day" }
        if Set(days) == Set(RuleSchedule.weekdays) { return "every weekday" }
        if Set(days) == Set(RuleSchedule.weekend) { return "every weekend" }
        let names = ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return "every " + days.sorted().compactMap { $0 >= 1 && $0 <= 7 ? names[$0] : nil }.joined(separator: " and ")
    }

    static func clock(_ h: Int, _ m: Int) -> String {
        let hour12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d %@", hour12, m, h < 12 ? "AM" : "PM")
    }

    public static func trigger(_ t: RuleTrigger) -> String {
        switch t {
        case .batteryBelow(let n): return "your battery drops to \(n)%"
        case .chargerConnected: return "you plug in your charger"
        case .chargerDisconnected: return "you unplug your charger"
        case .bluetooth(let c, let name): return (name.map { "your \($0) \(c ? "connects" : "disconnects")" }) ?? "a Bluetooth device \(c ? "connects" : "disconnects")"
        case .download(let ext, let part):
            var s = "a download finishes"
            if let ext, !ext.isEmpty { s = "a .\(ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))) file finishes downloading" }
            if let part, !part.isEmpty { s += " with “\(part)” in its name" }
            return s
        case .calendar(let m): return m == 0 ? "a meeting starts" : "a meeting is \(m) minute\(m == 1 ? "" : "s") away"
        case .timerFinished: return "your focus timer finishes"
        case .appOpened(let a): return "you open \(a)"
        case .wake: return "you wake your Mac"
        case .time(let s):
            if let n = s.everyMinutes { return n % 60 == 0 ? "it's every \(n / 60 == 1 ? "hour" : "\(n / 60) hours")" : "it's every \(n) minutes" }
            return "it's \(clock(s.hour, s.minute)) " + dayWords(s.days).replacingOccurrences(of: "every ", with: "on ").replacingOccurrences(of: "on day", with: "every day")
        }
    }

    public static func action(_ a: RuleAction) -> String {
        switch a {
        case .notify(let t): return "show “\(t)” in the notch"
        case .speak(let t): return "say “\(t)”"
        case .media(let m): return m == .play ? "play music" : (m == .pause ? "pause the music" : (m == .next ? "skip to the next song" : "go back a song"))
        case .volume(let v):
            if v == ActionClauseParser.louder { return "turn the volume up" }
            if v == ActionClauseParser.quieter { return "turn the volume down" }
            return v == nil ? "mute your Mac" : (v == ActionClauseParser.unmute ? "unmute your Mac" : "set the volume to \(v!)%")
        case .startTimer(let m): return "start a \(m)-minute focus timer"
        case .openApp(let n): return "open \(n)"
        case .quitApp(let n): return "close \(n)"
        case .openURL(let u): return "open \(u.replacingOccurrences(of: "https://", with: ""))"
        case .runShortcut(let n): return "run your “\(n)” shortcut"
        case .mode(let m): return m == .normal ? "go back to normal mode" : "start \(m.title.lowercased()) mode"
        case .brief(let k): return k == .morning ? "give you your morning brief" : "give you your daily recap"
        case .playMusic(let q, let app): return "play “\(q)”" + (app.map { " on \($0)" } ?? "")
        case .typeText(let t): return "type “\(t)”"
        case .openSite(let s, let b): return "open \(s)" + (b.map { " in \($0)" } ?? "")
        case .pressKey(let k): return k == "return" ? "press Return (send)" : "press \(k)"
        case .webSearch(let q, let s, let b): return "search \(s == "youtube" ? "YouTube" : "the web") for “\(q)”" + (b.map { " in \($0)" } ?? "")
        case .newTab(let s, let b): return "open " + (s.map { "\($0) in a new tab" } ?? "a new tab") + (b.map { " in \($0)" } ?? "")
        }
    }

    public static func sentence(_ r: KikiRule) -> String {
        var t = trigger(r.trigger)
        if case .time(let s) = r.trigger, s.everyMinutes == nil {
            t = "it's \(clock(s.hour, s.minute)) \(dayWords(s.days))"
        }
        let acts = r.actions.map(action)
        let joined = acts.count <= 1 ? (acts.first ?? "do nothing") : acts.dropLast().joined(separator: ", ") + " and " + acts.last!
        return "When \(t), \(joined)."
    }
}

// MARK: - Validation

public enum RuleValidator {
    public static let maxRules = 25

    /// Why a rule can't be saved, or nil. Keeps rules sane and safe.
    public static func problem(_ r: KikiRule) -> String? {
        if r.actions.isEmpty { return "A rule needs something to do." }
        if r.actions.count > 4 { return "A rule can do at most 4 things." }
        switch r.trigger {
        case .batteryBelow(let n): if !(3...90).contains(n) { return "Pick a battery level between 3% and 90%." }
        case .calendar(let m): if !(0...60).contains(m) { return "Pick 0 to 60 minutes before a meeting." }
        case .time(let s):
            if let n = s.everyMinutes { if n < 5 { return "Rules can repeat at most every 5 minutes." } }
            else if !(0..<24).contains(s.hour) || !(0..<60).contains(s.minute) { return "That time of day isn't valid." }
        case .appOpened(let a): if a.trimmingCharacters(in: .whitespaces).count < 2 { return "Which app?" }
        default: break
        }
        for a in r.actions {
            switch a {
            case .notify(let t), .speak(let t): if t.trimmingCharacters(in: .whitespaces).isEmpty || t.count > 200 { return "The message is empty or too long." }
            case .volume(let v): if let v, ![ActionClauseParser.unmute, ActionClauseParser.louder, ActionClauseParser.quieter].contains(v), !(0...100).contains(v) { return "Volume must be between 0 and 100." }
            case .startTimer(let m): if !(1...180).contains(m) { return "Timers can be 1 to 180 minutes." }
            case .openURL(let u): if !isSafeURL(u) { return "Rules can only open https links." }
            case .openSite(let s, _): if SiteDirectory.resolve(s, guess: true) == nil { return "I don't know that website." }
            case .webSearch(let q, _, _): if q.trimmingCharacters(in: .whitespaces).isEmpty || q.count > 300 { return "What should I search for?" }
            case .newTab(let s, _): if let s, SiteDirectory.resolve(s, guess: true) == nil { return "I don't know that website." }
            case .typeText, .pressKey: return "Rules can't type or press keys for you. Ask me directly instead."
            case .playMusic(let q, _): if q.trimmingCharacters(in: .whitespaces).isEmpty || q.count > 120 { return "Which song?" }
            case .openApp(let n), .quitApp(let n), .runShortcut(let n): if n.trimmingCharacters(in: .whitespaces).isEmpty || n.count > 80 { return "That name isn't valid." }
            default: break
            }
        }
        return nil
    }

    public static func isSafeURL(_ s: String) -> Bool {
        guard let u = URL(string: s), u.scheme == "https", let h = u.host, h.contains(".") else { return false }
        return true
    }
}
