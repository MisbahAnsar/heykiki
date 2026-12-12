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
    /// reopen the microphone each time.
    public static let echoReleaseDelay: TimeInterval = 20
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
