import Foundation
import NudgeCore

/// "Hey Kiki" over music: when to cancel the Mac's own sound out of the microphone, and what may be paused.
func otherAudioTests() {
    let spotify = "com.spotify.client", braveHelper = "com.brave.Browser.helper"
    for b in [spotify, "com.apple.Music", "com.spotify.client.helper"] {
        check(OtherAudio.isNamedPlayer(b), "audio: \(b) is paused by name")
    }
    for b in [braveHelper, "com.brave.Browser", "com.google.Chrome.helper", "com.apple.WebKit.GPU", "org.videolan.vlc"] {
        check(OtherAudio.isKeyControlled(b), "audio: \(b) is paused with the play key")
    }
    for b in ["us.zoom.xos", "com.apple.FaceTime", "com.apple.finder", "com.google.ChromeCanaryish", ""] {
        check(!OtherAudio.isKeyControlled(b) && !OtherAudio.isNamedPlayer(b), "audio: '\(b)' is left alone")
    }

    check(OtherAudio.canPauseWithKey(playing: [braveHelper]), "audio: a browser video can be paused with the key")
    check(!OtherAudio.canPauseWithKey(playing: []), "audio: nothing playing, no key press")
    check(!OtherAudio.canPauseWithKey(playing: [braveHelper, spotify]), "audio: no key press while Spotify plays")
    check(!OtherAudio.canPauseWithKey(playing: ["us.zoom.xos"]), "audio: no key press for a call")

    check(OtherAudio.needsEchoCancellation(builtInSpeakers: true, playing: [spotify]), "echo: Spotify on the speakers")
    check(OtherAudio.needsEchoCancellation(builtInSpeakers: true, playing: [braveHelper]), "echo: a video on the speakers")
    check(!OtherAudio.needsEchoCancellation(builtInSpeakers: false, playing: [spotify]), "echo: not with headphones")
    check(!OtherAudio.needsEchoCancellation(builtInSpeakers: true, playing: []), "echo: not in a quiet room")
    check(!OtherAudio.needsEchoCancellation(builtInSpeakers: true, playing: ["com.apple.finder"]), "echo: not for system sounds")
    check(OtherAudio.echoReleaseDelay >= 5, "echo: a gap between songs doesn't switch it off")

    // After asking for music there is no follow-up listening; after anything else there is.
    for a: RuleAction in [.media(.play), .media(.next), .media(.previous), .playMusic("lo-fi", app: nil)] {
        check(a.startsMusic, "follow-up: none after \(a)")
    }
    for a: RuleAction in [.media(.pause), .volume(40), .openApp("Spotify"), .startTimer(5)] {
        check(!a.startsMusic, "follow-up: still listens after \(a)")
    }
    for said in ["continue the music", "resume the music", "play the song"] {
        var starts = false
        if case .control(let actions)? = ProIntentRouter.route(said) { starts = actions.contains(where: \.startsMusic) }
        check(starts, "follow-up: \u{201C}\(said)\u{201D} starts music")
    }

    // Echo cancellation changes the microphone's setup as it opens. It may be reopened a few times for that, not forever.
    var limiter = MicReopenLimiter()
    for n in 1...MicReopenLimiter.limit { check(limiter.allow(at: 100 + Double(n)), "mic: reopen \(n) after a setup change") }
    check(!limiter.allow(at: 105) && !limiter.allow(at: 108), "mic: stops reopening when the setup keeps changing")
    check(limiter.allow(at: 101 + MicReopenLimiter.window), "mic: allowed again once things have been quiet")

    check(HandsFreePolicy.wakeWindowOverlap >= 1 && HandsFreePolicy.wakeWindowOverlap < HandsFreePolicy.wakeWindow / 2,
          "wake: back-to-back requests overlap by about the length of \u{201C}Hey Kiki\u{201D}")
}
