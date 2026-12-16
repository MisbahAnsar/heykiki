import Foundation

/// Why she can't hear you, when waiting longer won't help. It is said on the card instead of "Listening…" that never ends.
public enum SpeechTrouble: Equatable, Sendable {
    case dictationOff
    case modelMissing
    case recogniserDown
    case microphoneSilent

    /// From the recogniser's error. The numbers are in Apple's SFSpeechRecognitionTask.h; every other one (no speech heard,
    /// cancelled, interrupted) is worth another try.
    public init?(errorDomain: String, code: Int) {
        guard errorDomain == "kLSRErrorDomain" else { return nil }
        switch code {
        case 102: self = .modelMissing
        case 201: self = .dictationOff
        case 300: self = .recogniserDown
        default: return nil
        }
    }

    public var message: String {
        switch self {
        case .dictationOff:
            return "Dictation is off on this Mac, so I can't understand speech. Turn it on in System Settings › Keyboard › Dictation, or type instead."
        case .modelMissing:
            return "macOS hasn't downloaded its speech model yet. Turn on Dictation in System Settings › Keyboard, give it a few minutes, then try again, or type instead."
        case .recogniserDown:
            return "macOS couldn't start speech recognition. Try again in a moment, or type instead."
        case .microphoneSilent:
            return "Your microphone is on but sends no sound. Check that it isn't muted, and which one is chosen in System Settings › Sound › Input, or type instead."
        }
    }
}
