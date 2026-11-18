import Foundation

// MARK: - Calendar: next meeting and alert schedule

/// A calendar event reduced to what the Island needs (EventKit stays in the app target).
public struct MeetingCandidate: Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var isCanceled: Bool
    public var isDeclined: Bool
    public var link: URL?

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false,
                isCanceled: Bool = false, isDeclined: Bool = false, link: URL? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end
        self.isAllDay = isAllDay; self.isCanceled = isCanceled; self.isDeclined = isDeclined; self.link = link
    }

    public var service: String? { MeetingLinks.service(for: link) }
}

public enum CalendarLogic {
    /// Lead times offered in Settings (minutes before the start).
    public static let leadChoices = [1, 5, 10, 15]
    public static let defaultLead = 5
    /// A meeting still counts as "next" for this long after it starts (late joiners still see Join).
    public static let stillNextAfterStart: TimeInterval = 5 * 60
    /// The "starting now" alert is only worth showing this soon after the start.
    public static let startAlertGrace: TimeInterval = 2 * 60

    public static func validLead(_ minutes: Int) -> Int { leadChoices.contains(minutes) ? minutes : defaultLead }

    /// Skips all-day, cancelled and declined events, and ones that ended or started a while ago.
    public static func isRelevant(_ m: MeetingCandidate, now: Date) -> Bool {
        !m.isAllDay && !m.isCanceled && !m.isDeclined && m.end > now && m.start > now.addingTimeInterval(-stillNextAfterStart)
    }

    /// The next relevant meeting starting within `horizon` (ongoing ones that just started included).
    public static func next(_ events: [MeetingCandidate], now: Date, horizon: TimeInterval = 12 * 3600) -> MeetingCandidate? {
        events.filter { isRelevant($0, now: now) && $0.start <= now.addingTimeInterval(horizon) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            .first
    }

    /// How many more meetings start later today after `next` (shown as "+2 later" in the expanded Island).
    public static func laterToday(_ events: [MeetingCandidate], after next: MeetingCandidate?, now: Date, calendar: Calendar = .current) -> Int {
        guard let next else { return 0 }
        return events.filter { isRelevant($0, now: now) && $0.id != next.id && $0.start > next.start && calendar.isDate($0.start, inSameDayAs: now) }.count
    }

    public enum AlertKind: String, Sendable { case lead, start }

    public static func alertKey(_ m: MeetingCandidate, _ kind: AlertKind) -> String {
        "\(m.id)@\(Int(m.start.timeIntervalSince1970)).\(kind.rawValue)"
    }

    /// When each alert for `m` is due. The start alert is skipped for a 1-minute lead (it would repeat itself).
    public static func alertTimes(_ m: MeetingCandidate, leadMinutes: Int) -> [(kind: AlertKind, at: Date)] {
        let lead = validLead(leadMinutes)
        var out: [(kind: AlertKind, at: Date)] = [(.lead, m.start.addingTimeInterval(-Double(lead) * 60))]
        if lead > 1 { out.append((.start, m.start)) }
        return out
    }

    /// The alert that should show right now, if any: a lead alert only before the start, a start alert
    /// only within `startAlertGrace` after it. Already-shown alerts (by key) are skipped.
    public static func dueAlert(_ m: MeetingCandidate, leadMinutes: Int, now: Date, shown: Set<String>) -> AlertKind? {
        for a in alertTimes(m, leadMinutes: leadMinutes).reversed() where !shown.contains(alertKey(m, a.kind)) && a.at <= now {
            switch a.kind {
            case .start where now < m.start.addingTimeInterval(startAlertGrace): return .start
            case .lead where now < m.start: return .lead
            default: continue
            }
        }
        return nil
    }

    /// When to look again: the next future alert, the moment `m` stops being "next", or a slow fallback.
    public static func nextWake(_ m: MeetingCandidate?, leadMinutes: Int, now: Date, fallback: TimeInterval = 3 * 3600) -> Date {
        var candidates = [now.addingTimeInterval(fallback)]
        if let m {
            candidates += alertTimes(m, leadMinutes: leadMinutes).map(\.at).filter { $0 > now }
            candidates.append(m.start.addingTimeInterval(stillNextAfterStart))
            candidates.append(m.end)
        }
        return candidates.filter { $0 > now }.min() ?? now.addingTimeInterval(fallback)
    }

    /// Short relative time for the expanded Island: "now", "in 4 min", "in 1 h 5 min", "in 3 h".
    public static func relative(to start: Date, now: Date) -> String {
        let s = start.timeIntervalSince(now)
        if s <= 30 { return s > -stillNextAfterStart ? "now" : "started" }
        let mins = Int((s / 60).rounded(.up))
        if mins < 60 { return "in \(mins) min" }
        let h = mins / 60, r = mins % 60
        return r == 0 ? "in \(h) h" : "in \(h) h \(r) min"
    }
}

// MARK: - Bluetooth battery (from `system_profiler SPBluetoothDataType -json`)

public enum BluetoothBattery {
    public struct Levels: Equatable, Sendable {
        public var main: Int?, left: Int?, right: Int?, caseLevel: Int?
        public init(main: Int? = nil, left: Int? = nil, right: Int? = nil, caseLevel: Int? = nil) {
            self.main = main; self.left = left; self.right = right; self.caseLevel = caseLevel
        }
        public var isEmpty: Bool { main == nil && left == nil && right == nil && caseLevel == nil }
        /// "80%", or "L 80% R 75%" for earbuds (lowest bud shown first is not needed: keep L/R order).
        public var label: String? {
            if let l = left, let r = right { return "L \(l)% R \(r)%" }
            if let m = main ?? left ?? right { return "\(m)%" }
            return nil
        }
        public var lowest: Int? { [main, left, right].compactMap { $0 }.min() }
    }

    static func percent(_ v: Any?) -> Int? {
        guard let s = v as? String else { return (v as? NSNumber)?.intValue }
        let digits = s.filter(\.isNumber)
        guard let n = Int(digits), (0...100).contains(n) else { return nil }
        return n
    }

    /// "AA:BB:CC:DD:EE:FF" and "aa-bb-cc-dd-ee-ff" compare equal.
    public static func normalize(address: String) -> String {
        address.lowercased().filter { $0.isHexDigit }
    }

    /// Battery levels for the connected device matching `address` (preferred) or `name`.
    public static func levels(fromSystemProfilerJSON data: Data, address: String?, name: String?) -> Levels? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        let wantAddress = address.map(normalize(address:))
        for section in sections {
            guard let connected = section["device_connected"] as? [[String: Any]] else { continue }
            for entry in connected {
                for (deviceName, value) in entry {
                    guard let props = value as? [String: Any] else { continue }
                    let addr = (props["device_address"] as? String).map(normalize(address:))
                    let matches = (wantAddress != nil && addr == wantAddress) || ((wantAddress == nil || addr == nil) && deviceName == name)
                    guard matches else { continue }
                    let l = Levels(main: percent(props["device_batteryLevelMain"] ?? props["device_batteryLevel"]),
                                   left: percent(props["device_batteryLevelLeft"]),
                                   right: percent(props["device_batteryLevelRight"]),
                                   caseLevel: percent(props["device_batteryLevelCase"]))
                    return l.isEmpty ? nil : l
                }
            }
        }
        return nil
    }
}

// MARK: - Spotify in Brave: polling cadence

/// How often to read Brave's tabs. Cheap when nothing is there, quick while a Spotify tab plays.
public enum BravePollPolicy {
    public enum State: Equatable, Sendable {
        case confirmingControl      // a play/pause/skip press is waiting for confirmation
        case playing                // a Spotify tab is playing
        case paused                 // a Spotify tab exists but is paused, Brave in front
        case pausedInBackground     // paused and Brave not frontmost: only a media key or switching to Brave can resume it
        case noTab(misses: Int)     // Brave runs without a Spotify tab (consecutive empty reads)
        case waitingForConsent      // the user hasn't tapped Allow yet
        case denied                 // Automation was denied in System Settings
        case failed
    }

    public static func interval(_ s: State) -> TimeInterval {
        switch s {
        case .confirmingControl: return 0.35
        case .playing: return 2
        case .paused: return 4
        case .pausedInBackground: return 10
        case .noTab(let misses): return misses < 3 ? 8 : (misses < 6 ? 15 : 30)
        case .waitingForConsent, .denied: return 60
        case .failed: return 10
        }
    }
}
