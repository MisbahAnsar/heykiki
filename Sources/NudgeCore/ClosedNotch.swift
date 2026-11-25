import Foundation

// The closed Island while HeyKiki runs: the ghost in the left wing and exactly one signal in the right wing.
// Pure decisions, so they can be tested.

/// How the ghost behaves.
public enum KikiMood: Equatable, Sendable {
    case idle, listening, thinking, speaking
}

/// The one thing the right wing shows.
public enum ClosedSignal: Equatable, Sendable {
    /// Claude Code is waiting for an answer.
    case permission(count: Int)
    /// Kiki is listening, thinking or speaking (`.idle`: a Kiki session that is waiting on you or just finished).
    case kiki(KikiMood)
    case timer(FocusTimerState)
    case meeting(minutes: Int)
    case music(MediaSourceKind)
    case lowBattery(percent: Int)
    case pausedTimer(FocusTimerState)
    /// Nothing to report: the breathing "ready" dot.
    case ready
}

public struct ClosedNotchInputs: Equatable, Sendable {
    public var claudeWaiting: Int
    /// nil when there is no Kiki session and she isn't speaking.
    public var kiki: KikiMood?
    public var timer: FocusTimerState?
    public var meetingStart: Date?
    public var music: MediaSourceKind?
    public var lowBattery: Int?

    public init(claudeWaiting: Int = 0, kiki: KikiMood? = nil, timer: FocusTimerState? = nil, meetingStart: Date? = nil,
                music: MediaSourceKind? = nil, lowBattery: Int? = nil) {
        self.claudeWaiting = claudeWaiting; self.kiki = kiki; self.timer = timer; self.meetingStart = meetingStart
        self.music = music; self.lowBattery = lowBattery
    }
}

public enum ClosedNotch {
    /// A meeting shows in the closed notch this long before it starts.
    public static let meetingWindow: TimeInterval = 15 * 60
    public static let lowBatteryPercent = 20

    /// Priority: waiting for your answer, Kiki, running timer, meeting soon, music, low battery, paused timer, ready.
    public static func signal(_ i: ClosedNotchInputs, now: Date = Date()) -> ClosedSignal {
        if i.claudeWaiting > 0 { return .permission(count: i.claudeWaiting) }
        if let k = i.kiki { return .kiki(k) }
        if let t = i.timer, t.isRunning { return .timer(t) }
        if let m = i.meetingStart, let minutes = meetingMinutes(start: m, now: now) { return .meeting(minutes: minutes) }
        if let s = i.music { return .music(s) }
        if let b = i.lowBattery, b <= lowBatteryPercent { return .lowBattery(percent: b) }
        if let t = i.timer { return .pausedTimer(t) }
        return .ready
    }

    /// Whole minutes left (rounded up) while a meeting is within the window and hasn't started; otherwise nil.
    public static func meetingMinutes(start: Date, now: Date = Date()) -> Int? {
        let left = start.timeIntervalSince(now)
        guard left > 0, left <= meetingWindow else { return nil }
        return max(1, Int((left / 60).rounded(.up)))
    }

    /// The next moment the meeting countdown changes (it appears, loses a minute, or ends), so one timer is enough.
    public static func nextMeetingChange(start: Date, now: Date = Date()) -> Date? {
        let left = start.timeIntervalSince(now)
        guard left > 0 else { return nil }
        if left > meetingWindow { return start.addingTimeInterval(-meetingWindow) }
        return start.addingTimeInterval(-Double(Int((left / 60).rounded(.up)) - 1) * 60)
    }

    /// An idle Island is the wider "live" one while Kiki is shown in the closed notch, and not when expanded.
    public static func idleContent(showKiki: Bool, presentation: IslandPresentation) -> IslandContentKind {
        showKiki && presentation != .expanded ? .idleLive : .idle
    }

    /// Whether the ghost-and-signal layout replaces the closed content. Notices and the track banner stay as they are.
    public static func usesLiveView(showKiki: Bool, presentation: IslandPresentation, content: IslandContentKind) -> Bool {
        showKiki && presentation != .expanded && content != .notice && content != .mediaBump
    }
}
