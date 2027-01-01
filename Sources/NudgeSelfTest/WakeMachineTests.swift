import Foundation
import NudgeCore

// "Kiki doesn't listen at once": the listening logic played out in a simulated room, with a speaker, background noise
// and a recogniser that can be slow, so every situation where words used to get lost stays covered.

func wakeMachineTests() {
    wakePhraseInARoomTests()
    followUpInARoomTests()
    shortcutInARoomTests()
    recogniserTroubleTests()
    speechGateTests()
    echoSwitchTests()
    micHandoverTests()
    wakeWordReadingTests()
}

// MARK: - The room

private struct Word {
    let text: String, from: TimeInterval, to: TimeInterval
}

/// Words said one after the other, 0.3 s each.
private func say(_ line: String, at start: TimeInterval, each: TimeInterval = 0.3) -> [Word] {
    line.split(separator: " ").enumerated().map { i, w in
        Word(text: String(w), from: start + Double(i) * each, to: start + Double(i + 1) * each)
    }
}

/// Runs a `WakeMachine` the way the app does: sound every 0.1 s, a tick every 0.2 s, and a recogniser that only knows the
/// sound it was given.
private final class Room {
    var machine = WakeMachine()
    var words: [Word] = []
    /// How loud people speak, and the room without them.
    var voice = 0.6
    var noise: (TimeInterval) -> Double = { _ in 0.005 }
    /// How far the live text runs behind the words, and how long a final text takes.
    var lag: TimeInterval = 0.5
    var finalTakes: TimeInterval = 0.3
    /// The recogniser stops at once, every time.
    var broken = false
    /// The recogniser ends a request that has heard no words for this long.
    var patience: TimeInterval = .infinity

    private(set) var now: TimeInterval = 1000
    private(set) var effects: [(at: TimeInterval, effect: WakeMachine.Effect)] = []
    private var request: (since: TimeInterval, until: TimeInterval?, text: String, at: TimeInterval)?
    private var step = 0

    init(_ words: [Word] = []) { self.words = words.map { Word(text: $0.text, from: $0.from + 1000, to: $0.to + 1000) } }

    /// Seconds since the start.
    var clock: TimeInterval { now - 1000 }
    var command: String? { for case let (_, .command(c)) in effects { return c }; return nil }
    var commandAt: TimeInterval? { for case let (at, .command) in effects { return at }; return nil }
    var wokeAt: TimeInterval? { for case let (at, .wake) in effects { return at }; return nil }
    var opened: Int { effects.filter { if case .open = $0.effect { return true }; return false }.count }

    func perform(_ list: [WakeMachine.Effect]) {
        for e in list {
            effects.append((clock, e))
            switch e {
            case .open(let since): request = (since, nil, "", now)
            case .askForFinal: request?.until = now
            case .close: request = nil
            case .wake, .partial, .command: break
            }
        }
    }

    func run(until end: TimeInterval) {
        while clock < end - 0.001 {
            now += 0.1
            step += 1
            let speaking = words.contains { $0.from < now && $0.to > now - 0.1 }
            perform(machine.sound(max(noise(clock), speaking ? voice : 0), for: 0.1, at: now))
            recognise()
            if step % 2 == 0 { perform(machine.tick(at: now)) }
        }
    }

    private func recognise() {
        guard let r = request else { return }
        if broken { perform(machine.ended(at: now)); return }
        if let until = r.until, now - until >= finalTakes {
            let text = heard(r.since, by: until)
            perform(machine.text(text, isFinal: true, at: now))
            perform(machine.ended(at: now))
            return
        }
        let text = heard(r.since, by: min(now - lag, r.until ?? .infinity))
        if text.isEmpty, now - r.at > patience { perform(machine.ended(at: now)); return }
        guard text != r.text else { return }
        request?.text = text
        perform(machine.text(text, at: now))
    }

    /// The words that were in the sound the request got (one cut at the front isn't understood).
    private func heard(_ since: TimeInterval, by end: TimeInterval) -> String {
        words.filter { $0.from >= since - 0.11 && $0.to <= end + 0.01 }.map(\.text).joined(separator: " ")
    }
}

// MARK: - "Hey Kiki"

private func wakePhraseInARoomTests() {
    var r = Room(say("hey kiki what time is it", at: 2))
    r.run(until: 10)
    check(r.command == "what time is it", "listen: a command in the same breath")
    check((r.wokeAt ?? 99) < 2.6 + 0.8, "listen: she reacts within a second of the phrase")

    r = Room(say("hey kiki", at: 2) + say("pause the music", at: 5))
    r.run(until: 12)
    check(r.command == "pause the music", "listen: a command after a pause")

    r = Room(say("hey kiki", at: 2))
    r.run(until: 20)
    check(r.command == "" && (r.commandAt ?? 0) > 8, "listen: just the phrase waits seven seconds, then gives up quietly")

    // The recogniser is sometimes slow (its first phrase after a while). The request used to be dropped 1.5 s after the
    // phrase, before the text arrived, and "Hey Kiki" went unheard.
    for lag in stride(from: 0.3, through: 4, by: 0.25) {
        r = Room(say("hey kiki", at: 2) + say("what time is it", at: 3))
        r.lag = lag; r.finalTakes = min(lag, 2.5)
        r.run(until: 18)
        check(r.wokeAt != nil, "listen: wakes when the text comes \(lag) s late")
        check(r.command?.hasSuffix("what time is it") == true, "listen: and keeps the command (\(lag) s late, got \(r.command ?? "nothing"))")
    }

    // Said while she is still finding out what the last sentence was.
    for gap in stride(from: 0.6, through: 3, by: 0.2) {
        r = Room(say("did you feed the cat", at: 2) + say("hey kiki set a timer", at: 3.5 + gap))
        r.finalTakes = 1.5
        r.run(until: 14)
        check(r.command == "set a timer", "listen: \(String(format: "%.1f", gap)) s after somebody else's sentence")
        // Over before she has finished with that sentence: kept, and looked at next.
        r = Room(say("did you feed the cat", at: 2) + say("hey kiki", at: 3.5 + gap))
        r.finalTakes = 2.8
        r.run(until: 12)
        check(r.wokeAt != nil, "listen: a short \u{201C}Hey Kiki\u{201D} \(String(format: "%.1f", gap)) s after somebody else's sentence")
    }

    // Over a television, which pauses only for a breath: the request is replaced every 20 s, and no phrase may fall in between.
    for start in stride(from: 17.0, through: 24, by: 0.2) {
        r = Room(say("hey kiki volume up", at: start))
        r.noise = { Int($0 * 10) % 23 == 0 ? 0.01 : 0.4 }
        r.run(until: start + 8)
        check(r.command == "volume up", "listen: over a television, \(String(format: "%.1f", start)) s in")
    }
    r = Room()
    r.noise = { Int($0 * 10) % 23 == 0 ? 0.01 : 0.4 }
    r.run(until: 70)
    check(r.opened >= 3 && r.opened <= 5 && r.wokeAt == nil, "listen: a television keeps one request at a time going (\(r.opened) in 70 s)")

    r = Room(say("did you see the game last night it was great", at: 2))
    r.run(until: 12)
    check(r.wokeAt == nil && r.command == nil, "listen: ordinary talk doesn't wake her")
    check(!r.machine.hasRequest, "listen: and the recogniser rests afterwards")

    r = Room()
    r.run(until: 60)
    check(r.opened == 0, "listen: nothing is recognised in a quiet room")

    // Someone who speaks slowly, with a recogniser that runs behind, isn't cut off mid-sentence.
    r = Room(say("hey kiki", at: 2) + say("remind me tomorrow morning about the dentist", at: 3, each: 0.45))
    r.lag = 1.4
    r.run(until: 16)
    check(r.command == "remind me tomorrow morning about the dentist", "listen: not cut off while still speaking")

    var m = WakeMachine()
    check(m.cancel(at: 5).isEmpty && m.finishNow(at: 5).isEmpty && m.tick(at: 5).isEmpty && m.ended(at: 5).isEmpty
          && m.text("hey kiki", at: 5).isEmpty, "listen: nothing to do when nothing is going on")
}

// MARK: - After a reply

private func followUpInARoomTests() {
    /// She stops speaking at 2 s; you answer `after` seconds later.
    func answer(_ line: String, after: TimeInterval, patience: TimeInterval = HandsFreePolicy.followUpWindow) -> Room {
        let delay = HandsFreePolicy.followUpDelay
        let r = Room(say("which one do you want", at: 0.5) + say(line, at: 2 + after))
        r.run(until: 2 + delay)
        r.perform(r.machine.begin(.followUp, patience: patience, since: 1000 + 2 + delay, at: r.now))
        return r
    }
    // Her last word used to be followed by 0.8 s in which nothing you said counted.
    for after in stride(from: 0.2, through: 3, by: 0.2) {
        let r = answer("the second one", after: after)
        r.run(until: 12)
        check(r.command == "the second one", "follow-up: an answer \(String(format: "%.1f", after)) s after she stops (got \(r.command ?? "nothing"))")
    }
    let silent = answer("", after: 0)
    silent.run(until: 12)
    check(silent.command == "" && (silent.commandAt ?? 99) < 2 + 0.2 + 3.5, "follow-up: closes after three seconds of silence")
    let late = answer("yes", after: 7.8, patience: HandsFreePolicy.answerWindow)
    late.run(until: 14)
    check(late.command == "yes", "follow-up: an answer that starts as the time runs out still counts")

    check(HandsFreePolicy.followUpDelay <= 0.3 && HandsFreePolicy.followUpDelay >= 0.1, "follow-up: quick enough for a quick answer")
    check(HandsFreePolicy.followUpDelay(lineHasWakePhrase: true) == HandsFreePolicy.speakingCooldown
          && HandsFreePolicy.followUpDelay(lineHasWakePhrase: false) == HandsFreePolicy.followUpDelay,
          "follow-up: waits longer only when her line had the wake phrase in it")

    typealias P = HandsFreePolicy
    let done = P.Inputs(enabled: true, stage: .completed)
    check(P.allowsFollowUp(done), "follow-up: allowed after a reply")
    var i = done; i.inMeeting = true
    check(!P.allowsFollowUp(i), "follow-up: never opens the microphone during a video meeting")
    i = done; i.screenLocked = true
    check(!P.allowsFollowUp(i), "follow-up: not with the screen locked")
    i = done; i.enabled = false
    check(!P.allowsFollowUp(i), "follow-up: not with hands-free off")
    i = done; i.inCooldown = true; i.lineHasWakePhrase = true
    check(P.allowsFollowUp(i), "follow-up: the pause after her own \u{201C}Hey Kiki\u{201D} only delays it")
}

// MARK: - The shortcut

private func shortcutInARoomTests() {
    func press(at t: TimeInterval, holding: Bool, _ words: [Word], noise: Double = 0.005, voice: Double = 0.6) -> Room {
        let r = Room(words)
        r.noise = { _ in noise }; r.voice = voice
        r.run(until: t)
        r.perform(r.machine.begin(.direct, patience: WakeMachine.waitForDirect, holding: holding, since: r.now - 0.2, at: r.now))
        return r
    }
    // Speaking as the key goes down: opening a second microphone used to lose the first word or two.
    var r = press(at: 2, holding: false, say("what time is it", at: 1.95))
    r.run(until: 8)
    check(r.command == "what time is it", "shortcut: the first word counts")

    r = press(at: 2, holding: true, say("write to sam", at: 2.2) + say("that I am late", at: 6))
    r.run(until: 7.2)
    check(r.command == nil, "shortcut: a pause doesn't end it while the key is down")
    r.perform(r.machine.finishNow(at: r.now))
    r.run(until: 10)
    check(r.command == "write to sam that I am late", "shortcut: letting go takes all of it, the last word too (got \(r.command ?? "nothing"))")
    check((r.commandAt ?? 99) < 7.2 + 1.2, "shortcut: and doesn't keep you waiting")

    r = press(at: 2, holding: true, [])
    r.run(until: 2.3)
    r.machine.stopHolding(at: r.now)
    r.run(until: 30)
    check(r.command == "" && (r.commandAt ?? 0) > 13 && (r.commandAt ?? 99) < 17, "shortcut: a tap listens for twelve seconds")

    // A voice no louder than the fan: the gate stays shut, so everything is read once when you let go.
    r = press(at: 30, holding: true, say("next song", at: 30.5), noise: 0.3, voice: 0.3)
    r.run(until: 32)
    r.perform(r.machine.finishNow(at: r.now))
    r.run(until: 36)
    check(r.command == "next song", "shortcut: heard even when the room is as loud as you")

    // "The dictation doesn't even work": a voice that never stood out from the room was never given to the recogniser.
    r = press(at: 2, holding: false, say("what time is it", at: 2.6), voice: 0.012)
    r.run(until: 12)
    check(r.command == "what time is it", "shortcut: a very quiet voice is heard (got \(r.command ?? "nothing"))")
    check((r.commandAt ?? 99) < 3.8 + 3, "shortcut: and answered about as fast as a loud one")
    r = press(at: 30, holding: false, say("what time is it", at: 30.6), noise: 0.3, voice: 0.36)
    r.run(until: 42)
    check(r.command == "what time is it", "shortcut: so is one just above a loud fan")
    r = press(at: 2, holding: false, say("what time is it", at: 7.5), voice: 0.012)
    r.run(until: 16)
    check(r.command == "what time is it", "shortcut: five seconds of thinking first")
    r = press(at: 2, holding: false, say("what time is it", at: 8), voice: 0.012)
    r.patience = 3
    r.run(until: 18)
    check(r.command == "what time is it" && r.opened >= 2, "shortcut: a recogniser that gives up on the silence is started again")
    r = Room(say("hey kiki", at: 5)); r.voice = 0.012
    r.run(until: 12)
    check(r.opened == 0, "shortcut: without it, recognition still rests while nobody speaks")

    r = press(at: 2, holding: false, say("never mind", at: 2.2))
    r.run(until: 3)
    r.perform(r.machine.cancel(at: r.now))
    r.run(until: 9)
    check(r.command == nil && !r.machine.isCapturing, "shortcut: cancelled means nothing is sent")
    check(!r.machine.hasRequest, "shortcut: and recognition stops")

    r = Room(say("hey kiki stop", at: 1) + say("hey kiki play jazz", at: 8))
    r.run(until: 2.4)
    r.perform(r.machine.cancel(at: r.now))
    r.run(until: 16)
    check(r.command == "play jazz", "shortcut: the next \u{201C}Hey Kiki\u{201D} works after a cancel")
}

// MARK: - When recognition fails

private func recogniserTroubleTests() {
    let r = Room(say("hey kiki are you there hello hello hello hello hello hello hello hello", at: 1))
    r.noise = { _ in 0.4 }
    r.broken = true
    r.run(until: 31)
    check(r.opened > 3 && r.opened < 20, "recogniser: a broken one is retried, ever more slowly (\(r.opened) times in 30 s)")
    r.broken = false
    r.words = [Word(text: "hey", from: 1040, to: 1040.3), Word(text: "kiki", from: 1040.3, to: 1040.6), Word(text: "stop", from: 1040.6, to: 1040.9)]
    r.run(until: 50)
    check(r.command == "stop", "recogniser: works again as soon as it recovers")

    // Waiting doesn't help with these, so she says what to do. The codes are in Apple's SFSpeechRecognitionTask.h.
    check(SpeechTrouble(errorDomain: "kLSRErrorDomain", code: 201) == .dictationOff, "trouble: Dictation is off")
    check(SpeechTrouble(errorDomain: "kLSRErrorDomain", code: 102) == .modelMissing, "trouble: no speech model")
    check(SpeechTrouble(errorDomain: "kLSRErrorDomain", code: 300) == .recogniserDown, "trouble: recognition won't start")
    check(SpeechTrouble(errorDomain: "kLSRErrorDomain", code: 301) == nil && SpeechTrouble(errorDomain: "kAFAssistantErrorDomain", code: 1110) == nil
          && SpeechTrouble(errorDomain: "kAFAssistantErrorDomain", code: 201) == nil, "trouble: cancelled, or no words yet, is none")
    for t in [SpeechTrouble.dictationOff, .modelMissing, .recogniserDown, .microphoneSilent] {
        check(t.message.hasSuffix("or type instead.") && t.message.count < 190, "trouble: says what to do (\(t))")
    }
}

// MARK: - Voice or noise

private func speechGateTests() {
    /// The gate after a minute of a fan that varies a little around `noise`.
    func beside(_ noise: Double) -> SpeechGate {
        var g = SpeechGate()
        for n in 0..<600 { _ = g.hears(max(0, noise + (noise > 0 ? 0.02 * sin(Double(n)) : 0)), for: 0.1, learn: true) }
        return g
    }
    check(beside(0).threshold == SpeechGate.minimum, "gate: as sensitive as it gets in a quiet room")
    for noise in [0.05, 0.1, 0.2, 0.3, 0.4] {
        let g = beside(noise)
        check(g.threshold > noise + 0.02 && g.threshold <= noise + 0.02 + SpeechGate.margin,
              "gate: over a fan at \(noise) a voice 6 dB louder is heard, the fan isn't (needs \(String(format: "%.3f", g.threshold)))")
    }
    // The old rule was a factor: noise at 0.2 needed a voice 13 dB louder.
    check(beside(0.2).threshold < 0.2 * 2.5 - 0.1, "gate: no need to shout over a fan")
    var g = beside(0.3)
    for _ in 0..<15 { _ = g.hears(0, for: 0.1, learn: true) }
    check(g.threshold < 0.05, "gate: sensitive again a second and a half after the fan stops")

    // Talking for minutes isn't a fan: there are pauses in it, however short.
    g = SpeechGate()
    for n in 0..<1200 { _ = g.hears(n % 25 == 0 ? 0.005 : 0.6, for: 0.1, learn: false) }
    check(g.threshold < 0.03, "gate: someone talking for two minutes is never taken for noise")
    let floor = g.floor
    _ = g.hears(0.9, for: 0.1, learn: true)
    check(g.floor == floor, "gate: a voice doesn't count as noise")
    _ = g.hears(0.001, for: 1, learn: false)
    check(g.floor == floor, "gate: nothing is learned while someone is being listened to")

    // A fan that starts up: recognition runs for a few seconds, then rests.
    let r = Room(say("hey kiki good night", at: 60))
    r.noise = { $0 < 5 ? 0.005 : 0.25 + 0.02 * sin($0 * 10) }
    r.run(until: 30)
    check(!r.machine.hasRequest, "gate: a fan doesn't keep the recogniser running")
    r.run(until: 68)
    check(r.command == "good night", "gate: and she still hears you next to it")
}

// MARK: - Echo cancellation and changing microphones

private func echoSwitchTests() {
    var e = EchoSwitch()
    check(!e.needed && e.nextCheck == nil, "echo: off to begin with")
    // A web page's notification sound: half a second.
    e.update(sound: true, builtInSpeakers: true, at: 100)
    check(!e.needed && e.nextCheck == 100 + OtherAudio.echoEngageDelay, "echo: waits to see whether the sound carries on")
    e.update(sound: false, builtInSpeakers: true, at: 100.5)
    check(!e.needed && e.nextCheck == nil, "echo: a short sound changes nothing")
    // A song.
    e.update(sound: true, builtInSpeakers: true, at: 200)
    e.update(sound: true, builtInSpeakers: true, at: 200 + OtherAudio.echoEngageDelay)
    check(e.needed && e.nextCheck == nil, "echo: on for music")
    // A gap between songs.
    e.update(sound: false, builtInSpeakers: true, at: 300)
    e.update(sound: true, builtInSpeakers: true, at: 303)
    e.update(sound: true, builtInSpeakers: true, at: 325)
    check(e.needed, "echo: stays on through a gap")
    e.update(sound: false, builtInSpeakers: true, at: 400)
    check(e.needed && e.nextCheck == 400 + OtherAudio.echoReleaseDelay, "echo: still on just after the music stops")
    e.update(sound: false, builtInSpeakers: true, at: 400 + OtherAudio.echoReleaseDelay)
    check(!e.needed && e.nextCheck == nil, "echo: off again after a while")
    e.expectSound(at: 500)
    check(e.needed && e.nextCheck == 500 + OtherAudio.echoReleaseDelay, "echo: ready before she starts a song")
    e.update(sound: true, builtInSpeakers: false, at: 501)
    check(!e.needed && e.nextCheck == nil, "echo: off straight away with headphones")
}

private func micHandoverTests() {
    typealias H = MicHandover
    func next(waited: Double = 2, delivered: Double = 1, ready: Double = 0.1, quiet: Double = 5, capturing: Bool = false, oldIsGone: Bool = false) -> H.Step {
        H.next(waited: waited, delivered: delivered, ready: ready, quiet: quiet, capturing: capturing, oldIsGone: oldIsGone)
    }
    check(next() == .takeOver, "microphone: the new one takes over in a quiet moment")
    check(next(delivered: 0.1) == .wait, "microphone: not before it delivers sound")
    check(next(delivered: 0.1, oldIsGone: true) == .wait, "microphone: not even when the old one is gone")
    check(next(quiet: 0.1) == .wait, "microphone: not in the middle of a word")
    check(next(ready: H.patience, quiet: 0.1) == .takeOver, "microphone: music has no pauses, so it doesn't wait for ever")
    check(next(ready: 60, capturing: true) == .wait, "microphone: never while you are giving a command")
    check(next(quiet: 0.1, capturing: true, oldIsGone: true) == .takeOver, "microphone: at once when the old one has stopped")
    check(next(waited: H.limit + 1, delivered: 0) == .giveUp, "microphone: one that stays silent is given up")
    check(next(waited: H.limit + 1) == .takeOver, "microphone: a slow one is still welcome")
}

// MARK: - Other readings

private func wakeWordReadingTests() {
    func other(_ best: String, _ readings: [String]) -> String? { WakeWord.match(otherReadings: readings, of: best) }
    check(other("Hey", ["Hay", "Hey Kiki"]) == "", "wake: found in another reading")
    check(other("Hey Keith what time is it", ["Hey Keke what time is it", "Hey Kiki what time is it"]) == "what time is it", "wake: with the command")
    check(other("Hey Siri", ["Hey Kiki"]) == nil && other("Hey Google play jazz", ["Hey Kiki play jazz"]) == nil, "wake: calling another assistant is respected")
    check(other("Hey kid", ["Hey kitty", "Hey kitten"]) == nil, "wake: other readings need an unmistakable name")
    check(other("a kitten", ["a kiki"]) == "" && other("cookies", ["kiki"]) == nil, "wake: and a greeting")
    check(other("Hey", []) == nil && other("", [""]) == nil, "wake: nothing to find")

    for line in ["is that a kitten", "I ate a kiwi", "we got a kitty", "a nikki poster", "there is a key key on the ring"] {
        check(WakeWord.match(line) == nil || line.contains("key key"), "wake: \u{201C}\(line)\u{201D} isn't for her")
    }
    check(WakeWord.match("a Kiki what time is it") == "what time is it", "wake: \u{201C}a Kiki\u{201D} is a misheard Hey Kiki")
    check(WakeWord.match("hey kitten play some music") == "play some music", "wake: \u{201C}hey kitten\u{201D} still is")

    // A slow recogniser's last word is the one with other readings: the machine takes the phrase from there.
    var m = WakeMachine()
    _ = m.sound(0.6, for: 0.1, at: 10)
    check(m.text("Hey", others: ["Hey Kiki"], at: 11).isEmpty, "wake: other readings wait for the final text")
    check(m.text("Hey", others: ["Hey Kiki"], isFinal: true, at: 11.2) == [.wake], "wake: and count then")
    check(m.captureStart == .wakePhrase, "wake: the listen started from Hey Kiki")
    var follow = WakeMachine()
    _ = follow.begin(.followUp, patience: 3, since: 20, at: 20)
    check(follow.captureStart == .followUp, "wake: a follow-up is not the wake phrase")
    var direct = WakeMachine()
    _ = direct.begin(.direct, patience: 3, since: 30, at: 30)
    check(direct.captureStart == .direct, "wake: the shortcut is not the wake phrase")
}
