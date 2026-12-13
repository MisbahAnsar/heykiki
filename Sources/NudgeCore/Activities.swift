import Foundation

// MARK: - Focus timer

/// A Pomodoro-style countdown. Pure value type: the remaining time is derived from `endsAt`, so the
/// state never needs to be republished every second (views tick on their own while it's visible).
public struct FocusTimerState: Equatable, Sendable {
    public enum Kind: String, Sendable { case focus, rest }
    public var kind: Kind
    public var total: TimeInterval
    /// Set while running.
    public var endsAt: Date?
    /// Set while paused.
    public var remainingWhenPaused: TimeInterval?

    public static func start(_ kind: Kind, duration: TimeInterval, now: Date = Date()) -> FocusTimerState {
        FocusTimerState(kind: kind, total: max(1, duration), endsAt: now.addingTimeInterval(max(1, duration)), remainingWhenPaused: nil)
    }

    public var isRunning: Bool { endsAt != nil }

    public func remaining(at now: Date = Date()) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        return max(0, remainingWhenPaused ?? total)
    }

    /// Fraction elapsed, 0...1.
    public func progress(at now: Date = Date()) -> Double {
        guard total > 0 else { return 1 }
        return min(1, max(0, 1 - remaining(at: now) / total))
    }

    public func paused(at now: Date = Date()) -> FocusTimerState {
        guard isRunning else { return self }
        var s = self; s.remainingWhenPaused = remaining(at: now); s.endsAt = nil; return s
    }

    public func resumed(at now: Date = Date()) -> FocusTimerState {
        guard !isRunning else { return self }
        var s = self; s.endsAt = now.addingTimeInterval(remaining(at: now)); s.remainingWhenPaused = nil; return s
    }

    /// Add time to a running or paused timer (e.g. +5 min), keeping the same kind.
    public func extended(by seconds: TimeInterval, at now: Date = Date()) -> FocusTimerState {
        let add = max(0, seconds)
        var s = self
        s.total += add
        if let endsAt {
            s.endsAt = endsAt.addingTimeInterval(add)
        } else {
            s.remainingWhenPaused = remaining(at: now) + add
        }
        return s
    }

    public var title: String { kind == .focus ? "Focus" : "Break" }

    /// "24:59" (or "1:05:00").
    public static func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

// MARK: - Battery

public struct BatterySnapshot: Equatable, Sendable {
    public var percent: Int
    public var onAC: Bool
    public var isCharging: Bool
    public init(percent: Int, onAC: Bool, isCharging: Bool) { self.percent = percent; self.onAC = onAC; self.isCharging = isCharging }
}

public enum BatteryEvent: Equatable, Sendable {
    case connected(percent: Int, charging: Bool)
    case disconnected(percent: Int)
    case low(percent: Int, threshold: Int)
}

public enum BatteryLogic {
    public static let lowThresholds = [20, 10]

    /// Events between two power-source snapshots. The first snapshot (previous == nil) is silent.
    public static func events(previous: BatterySnapshot?, current: BatterySnapshot) -> [BatteryEvent] {
        guard let previous else { return [] }
        var out: [BatteryEvent] = []
        if !previous.onAC && current.onAC { out.append(.connected(percent: current.percent, charging: current.isCharging)) }
        if previous.onAC && !current.onAC { out.append(.disconnected(percent: current.percent)) }
        if !current.onAC {
            // Only the lowest newly crossed threshold, once per crossing.
            if let t = lowThresholds.filter({ previous.percent > $0 && current.percent <= $0 }).min() {
                out.append(.low(percent: current.percent, threshold: t))
            }
        }
        return out
    }

    public static func symbol(percent: Int, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// MARK: - Downloads

public enum DownloadFilter {
    static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload", "filepart", "aria2"]

    /// True for names that represent an in-progress or hidden file and must never be announced.
    public static func isPartial(_ name: String) -> Bool {
        if name.hasPrefix(".") || name.hasPrefix("~$") { return true }
        if name.hasPrefix("Unconfirmed ") && name.hasSuffix(".crdownload") { return true }
        let ext = (name as NSString).pathExtension.lowercased()
        return partialExtensions.contains(ext)
    }

    /// New, complete file names in `current` that weren't in `known`.
    public static func newFiles(known: Set<String>, current: Set<String>) -> [String] {
        current.subtracting(known).filter { !isPartial($0) }.sorted()
    }
}

// MARK: - Calendar

public enum MeetingLinks {
    private static let patterns = [
        #"https://meet\.google\.com/(lookup/)?[a-z0-9\-]+"#,
        #"https://([a-z0-9\-]+\.)?(zoom\.us|zoomgov\.com)/(j|my|w|s)/[A-Za-z0-9\-?=&./_%+]+"#,
        // Teams sends both the long "meetup-join" link and the newer short "/meet/<id>?p=" one.
        #"https://teams\.(microsoft\.com|cloud\.microsoft)/(l/meetup-join|meet)/[^\s"<>]+"#,
        #"https://teams\.live\.com/meet/[^\s"<>]+"#,
    ]

    /// First Google Meet / Zoom / Teams link found in the given texts (URL field, location, notes).
    public static func find(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) where !text.isEmpty {
            for p in patterns {
                if let r = text.range(of: p, options: [.regularExpression, .caseInsensitive]) {
                    // A link that ends a sentence or sits in brackets must not keep that punctuation.
                    let link = String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)]"))
                    if let u = URL(string: link) { return u }
                }
            }
        }
        return nil
    }

    /// "in 5 min", "in 1 min", "now".
    public static func timeUntil(_ start: Date, now: Date = Date()) -> String {
        let m = Int((start.timeIntervalSince(now) / 60).rounded())
        return m <= 0 ? "now" : "in \(m) min"
    }
}

// MARK: - Calendar formatting (countdown + service)

public extension MeetingLinks {
    /// "Meet", "Zoom", "Teams" for a recognised meeting link.
    static func service(for url: URL?) -> String? {
        guard let host = url?.host?.lowercased() else { return nil }
        if host == "meet.google.com" { return "Meet" }
        if host.hasSuffix("zoom.us") || host.hasSuffix("zoomgov.com") { return "Zoom" }
        if host.hasPrefix("teams.") { return "Teams" }
        return nil
    }

    /// Live countdown text for the notice accessory: "4:32", "12 min", "now", or "started 2 min ago".
    static func countdown(to start: Date, now: Date = Date()) -> String {
        let s = start.timeIntervalSince(now)
        if s <= 0 {
            let ago = Int((-s / 60).rounded(.down))
            return ago < 1 ? "now" : "\(ago) min ago"
        }
        if s < 10 * 60 {
            let secs = Int(s.rounded(.up))
            return String(format: "%d:%02d", secs / 60, secs % 60)
        }
        return "\(Int((s / 60).rounded())) min"
    }
}
