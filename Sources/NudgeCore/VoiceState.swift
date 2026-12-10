import Foundation

/// What Kiki's voice is doing right now, as one value the notch (and anything else that shows it) reads.
/// Set only by the hands-free coordinator from real events; everyone else reads it.
public enum VoiceState: String, Equatable, Sendable, CaseIterable {
    /// Hands-free off (or paused) and no session: today's dot / priority content.
    case idle
    /// Hands-free on and listening for "Hey Kiki".
    case wakeWordArmed
    /// A session is capturing speech (hotkey, mic button or after the wake phrase).
    case listening
    /// Transcribing / thinking / planning / running.
    case thinking
    /// Kiki's voice is playing.
    case speaking
    /// The session failed, or hands-free could not start (mic busy, permission revoked).
    case error
}

extension VoiceState {
    /// `stage` nil = no session. A typed request (`typing`) is not voice: it reads as thinking only once sent.
    public static func resolve(stage: AIStage?, handsFreeArmed: Bool, speaking: Bool, typing: Bool = false) -> VoiceState {
        switch stage {
        case .listening? where !typing, .transcribing?: return .listening
        default: break
        }
        if speaking { return .speaking }
        switch stage {
        case .thinking?, .planning?, .running?: return .thinking
        case .failed?: return .error
        default: return handsFreeArmed ? .wakeWordArmed : .idle
        }
    }

    /// Bridge to the existing ghost: nil while nothing is happening.
    public var mood: KikiMood? {
        switch self {
        case .idle, .wakeWordArmed: return nil
        case .listening: return .listening
        case .thinking: return .thinking
        case .speaking: return .speaking
        case .error: return .idle
        }
    }

    /// The voice is doing something the user should see over timers and music.
    public var isActive: Bool { self == .listening || self == .thinking || self == .speaking || self == .error }

    /// Short spoken description for VoiceOver.
    public var accessibilityLabel: String {
        switch self {
        case .idle: return "Kiki is off"
        case .wakeWordArmed: return "Kiki is ready. Say Hey Kiki"
        case .listening: return "Kiki is listening"
        case .thinking: return "Kiki is working on it"
        case .speaking: return "Kiki is speaking"
        case .error: return "Kiki couldn't listen"
        }
    }
}

/// When the hands-free microphone may be open. Pure, so every pause rule can be tested.
public enum HandsFreePolicy {
    public struct Inputs: Equatable, Sendable {
        /// The Settings toggle.
        public var enabled: Bool
        public var micAuthorized: Bool
        public var speechAuthorized: Bool
        /// Current session stage (nil: none).
        public var stage: AIStage?
        /// A hands-free command is being captured right now (it owns the microphone).
        public var capturing: Bool
        /// Kiki's voice is playing: never listen to herself.
        public var kikiSpeaking: Bool
        /// Kiki stopped speaking less than the cooldown ago (room echo).
        public var inCooldown: Bool
        public var screenLocked: Bool
        public var asleep: Bool
        /// A video meeting from the calendar is in progress.
        public var inMeeting: Bool
        /// Starting failed recently and a retry is scheduled.
        public var backingOff: Bool

        public init(enabled: Bool = false, micAuthorized: Bool = true, speechAuthorized: Bool = true, stage: AIStage? = nil,
                    capturing: Bool = false, kikiSpeaking: Bool = false, inCooldown: Bool = false, screenLocked: Bool = false,
                    asleep: Bool = false, inMeeting: Bool = false, backingOff: Bool = false) {
            self.enabled = enabled; self.micAuthorized = micAuthorized; self.speechAuthorized = speechAuthorized
            self.stage = stage; self.capturing = capturing; self.kikiSpeaking = kikiSpeaking; self.inCooldown = inCooldown
            self.screenLocked = screenLocked; self.asleep = asleep; self.inMeeting = inMeeting; self.backingOff = backingOff
        }
    }

    /// Why the microphone is closed, in plain words for Settings (nil = it should be open).
    public enum Pause: String, Equatable, Sendable {
        case off, needsPermission, screenLocked, asleep, inMeeting, kikiBusy, kikiSpeaking, retrying

        public var explanation: String {
            switch self {
            case .off: return "Off"
            case .needsPermission: return "Needs microphone and speech recognition access"
            case .screenLocked: return "Paused while the screen is locked"
            case .asleep: return "Paused while the Mac sleeps"
            case .inMeeting: return "Paused during a video meeting in your calendar"
            case .kikiBusy: return "Paused while Kiki is working"
            case .kikiSpeaking: return "Paused while Kiki is speaking"
            case .retrying: return "The microphone is busy. Trying again shortly"
            }
        }
    }

    /// nil: listen. Otherwise the first reason not to, in the order a user would want to hear it.
    public static func pause(_ i: Inputs) -> Pause? {
        guard i.enabled else { return .off }
        guard i.micAuthorized && i.speechAuthorized else { return .needsPermission }
        if i.asleep { return .asleep }
        if i.screenLocked { return .screenLocked }
        if i.capturing { return nil }   // mid-command: keep the microphone so the question isn't cut off
        if i.kikiSpeaking || i.inCooldown { return .kikiSpeaking }
        if let s = i.stage, s != .idle, !s.isTerminal { return .kikiBusy }
        if i.inMeeting { return .inMeeting }
        if i.backingOff { return .retrying }
        return nil
    }

    public static func shouldListen(_ i: Inputs) -> Bool { pause(i) == nil }

    /// While sound carries on without the wake phrase, a recognition request is replaced after this long, and the new
    /// one is given the last `wakeWindowOverlap` seconds again.
    public static let wakeWindow: TimeInterval = 20
    public static let wakeWindowOverlap: TimeInterval = 1.5

    /// Quiet time after Kiki stops speaking before the microphone reopens, so the tail of her voice can't wake her.
    public static let speakingCooldown: TimeInterval = 0.8

    /// After a spoken reply, listen for a follow-up without needing “Hey Kiki” again.
    public static let followUpWindow: TimeInterval = 3

    /// Retry delays after the microphone failed to start (busy, device switching). Gives up after the last one until
    /// something changes (device, wake, toggle).
    public static let retryDelays: [TimeInterval] = [1, 3, 10, 30]

    public static func retryDelay(afterFailures n: Int) -> TimeInterval? {
        guard n >= 1, n <= retryDelays.count else { return nil }
        return retryDelays[n - 1]
    }

    /// A timed, accepted calendar meeting with a call link is happening now.
    public static func meetingInProgress(_ meetings: [MeetingCandidate], now: Date = Date()) -> Bool {
        meetings.contains { isCall($0) && $0.start <= now && now < $0.end }
    }

    /// The next moment `meetingInProgress` can change, so one one-shot timer is enough.
    public static func nextMeetingChange(_ meetings: [MeetingCandidate], now: Date = Date()) -> Date? {
        meetings.filter(isCall).flatMap { [$0.start, $0.end] }.filter { $0 > now }.min()
    }

    private static func isCall(_ m: MeetingCandidate) -> Bool {
        !m.isAllDay && !m.isCanceled && !m.isDeclined && m.link != nil && m.end > m.start
    }
}

