import Foundation

/// Sound that other apps are playing: what Kiki pauses so she can hear you, and when she has to cancel it out of the
/// microphone to hear "Hey Kiki" at all.
public enum OtherAudio {
    /// Players Kiki pauses by name.
    public static let namedPlayers = ["com.spotify.client", "com.apple.Music"]

    /// Apps the keyboard's play/pause key can pause. A browser's sound comes from its helper processes
    /// (`com.google.Chrome.helper`), Safari's from WebKit's.
    public static let keyControlledApps = [
        "com.brave.Browser", "com.google.Chrome", "com.apple.Safari", "com.apple.WebKit.GPU", "org.mozilla.firefox",
        "com.microsoft.edgemac", "company.thebrowser.Browser", "company.thebrowser.dia", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "org.videolan.vlc", "com.colliderli.iina", "com.apple.QuickTimePlayerX", "com.apple.TV",
        "com.apple.podcasts",
    ]

    private static func belongs(_ bundle: String, to apps: [String]) -> Bool {
        apps.contains { bundle == $0 || bundle.hasPrefix($0 + ".") }
    }

    public static func isNamedPlayer(_ bundle: String) -> Bool { belongs(bundle, to: namedPlayers) }
    public static func isKeyControlled(_ bundle: String) -> Bool { belongs(bundle, to: keyControlledApps) }

    /// The play/pause key may be pressed: one of those apps is making sound, and no named player is (those are paused
    /// by name, and the key could start them again).
    public static func canPauseWithKey(playing: [String]) -> Bool {
        playing.contains(where: isKeyControlled) && !playing.contains(where: isNamedPlayer)
    }

    /// Cancel the Mac's own sound out of the microphone: only while music or video comes out of the built-in speakers,
    /// where the microphone hears it. Headphones don't leak into it.
    public static func needsEchoCancellation(builtInSpeakers: Bool, playing: [String]) -> Bool {
        builtInSpeakers && playing.contains { isNamedPlayer($0) || isKeyControlled($0) }
    }

    /// Keep cancelling this long after the sound stops, so a gap between songs (or the pause while you talk) doesn't
    /// change the microphone each time. Not longer than needed: it uses far more of the processor than plain listening.
    public static let echoReleaseDelay: TimeInterval = 20

    /// Sound has to carry on this long before it is worth cancelling. A browser's notification sound isn't.
    public static let echoEngageDelay: TimeInterval = 1.2
}

/// Turns echo cancellation on and off as sound comes and goes. Pure: it is given the time.
public struct EchoSwitch: Equatable, Sendable {
    public private(set) var needed = false
    private var soundSince: TimeInterval?
    private var quietSince: TimeInterval?

    public init() {}

    /// Sound started or stopped, the output changed, or the time `nextCheck` named has come.
    public mutating func update(sound: Bool, builtInSpeakers: Bool, at now: TimeInterval) {
        guard builtInSpeakers else { self = EchoSwitch(); return }   // headphones: off straight away
        if sound {
            quietSince = nil
            let since = soundSince ?? now
            soundSince = since
            if now >= since + OtherAudio.echoEngageDelay { needed = true }
        } else {
            soundSince = nil
            guard needed else { quietSince = nil; return }
            let since = quietSince ?? now
            quietSince = since
            if now >= since + OtherAudio.echoReleaseDelay { needed = false; quietSince = nil }
        }
    }

    /// Kiki is about to start music: be ready for its first note. Off again as usual if nothing plays.
    public mutating func expectSound(at now: TimeInterval) {
        guard !needed || quietSince != nil else { return }
        needed = true
        quietSince = now
    }

    /// When to call `update` again if nothing happens before then (nil: no need to).
    public var nextCheck: TimeInterval? {
        if needed { return quietSince.map { $0 + OtherAudio.echoReleaseDelay } }
        return soundSince.map { $0 + OtherAudio.echoEngageDelay }
    }
}

/// Changing microphones without going deaf: the new one is opened while the old one still listens, and takes over once it
/// delivers sound. (Closing one and then opening the other left her deaf for up to a second and a half each time a video
/// started or stopped.)
public enum MicHandover {
    /// Sound the new microphone must have delivered. Echo cancellation needs a moment to settle.
    public static let settle: TimeInterval = 0.3
    /// A microphone that hasn't delivered anything by then isn't going to.
    public static let limit: TimeInterval = 6
    /// Wait this long for a pause in what is being said. Not for ever: music has none.
    public static let patience: TimeInterval = 2.5

    public enum Step: Equatable, Sendable { case wait, takeOver, giveUp }

    /// - Parameters:
    ///   - waited: since the new microphone was asked for.
    ///   - delivered: how much sound it has delivered.
    ///   - ready: since it had delivered enough.
    ///   - quiet: since anybody last spoke.
    ///   - capturing: a command is being spoken.
    ///   - oldIsGone: the old microphone has stopped.
    public static func next(waited: TimeInterval, delivered: TimeInterval, ready: TimeInterval, quiet: TimeInterval,
                            capturing: Bool, oldIsGone: Bool) -> Step {
        guard delivered >= settle else { return waited > limit ? .giveUp : .wait }
        if oldIsGone { return .takeOver }
        if capturing { return .wait }
        if quiet < WakeMachine.pause, ready < patience { return .wait }
        return .takeOver
    }
}

/// The microphone's engine says its setup changed: how often it may be reopened before something is wrong.
///
/// Opening it with echo cancellation changes the setup once. Answering that by opening echo cancellation again
/// changed it again, forever, cutting into the music every two seconds.
public struct MicReopenLimiter: Equatable, Sendable {
    public static let limit = 3
    public static let window: TimeInterval = 10
    private var times: [TimeInterval] = []
    public init() {}

    public mutating func allow(at now: TimeInterval) -> Bool {
        times.removeAll { now - $0 >= Self.window }
        guard times.count < Self.limit else { return false }
        times.append(now)
        return true
    }
}
