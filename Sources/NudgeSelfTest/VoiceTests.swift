import Foundation
import CoreGraphics
import NudgeCore

// Voice UX: the voice state the notch reads, when hands-free may listen, how levels become bars, and the compact
// listening panel's size.

func voiceTests() {
    voiceStateTests()
    handsFreePolicyTests()
    meetingPauseTests()
    voiceLevelTests()
    listeningLayoutTests()
    wakePhraseTests()
    quickAnswerTests()
    voicePCMTests()
    voiceSpeakGateTests()
    sentenceSplitterTests()
}

private func voicePCMTests() {
    var leftover = Data()
    let a = Data([0x01, 0x00, 0x02])
    let frames = VoicePCM.frames(from: a, leftover: &leftover)
    check(frames == Data([0x01, 0x00]) && leftover == Data([0x02]), "pcm: odd trailing byte is held")
    let more = VoicePCM.frames(from: Data([0x03, 0x04, 0x00]), leftover: &leftover)
    check(more == Data([0x02, 0x03, 0x04, 0x00]) && leftover.isEmpty, "pcm: leftover joins the next chunk")
    leftover = Data()
    let even = VoicePCM.frames(from: Data([0x00, 0x00, 0xff, 0x7f]), leftover: &leftover)
    check(even.count == 4 && leftover.isEmpty, "pcm: even chunk is used as-is")
    leftover = Data()
    check(VoicePCM.frames(from: Data(), leftover: &leftover).isEmpty && leftover.isEmpty, "pcm: empty chunk")
    check(VoicePCM.sampleRate == 24_000 && VoicePCM.bytesPerSample == 2, "pcm: 24 kHz 16-bit")
    check(VoicePCM.duration(Data(count: 48_000)) == 1, "pcm: 1 second is 48000 bytes")
    check(VoicePCM.minBytesToStart % 2 == 0 && VoicePCM.minCompleteBytes > 0, "pcm: start/complete thresholds")
    check(VoicePCM.level(Data()) == 0, "pcm: empty level is silence")
    // Full-scale 16-bit sample (little-endian 0x7FFF) is loud; zeros are silent.
    let loud = Data([0xFF, 0x7F, 0xFF, 0x7F, 0x00, 0x80, 0x00, 0x80])
    let quiet = Data(count: 64)
    check(VoicePCM.level(loud) > VoicePCM.level(quiet), "pcm: loud chunk meters higher than silence")
    check(VoicePCM.level(quiet) == 0, "pcm: zeros are silence")
    let wav = Data("RIFF".utf8) + Data(count: 40) + Data([0x11, 0x00, 0x22, 0x00])
    check(VoicePCM.stripLeadingWavHeader(wav) == Data([0x11, 0x00, 0x22, 0x00]), "pcm: 44-byte WAV header is stripped")
    check(VoicePCM.stripLeadingWavHeader(Data([0x11, 0x00])) == Data([0x11, 0x00]), "pcm: raw PCM is left alone")
    var buf = Data("RIFF".utf8) + Data(count: 20)
    var decided = false
    check(!VoicePCM.consumeWavHeader(buffer: &buf, decided: &decided) && !decided, "pcm: short RIFF waits for the rest")
    buf.append(Data(count: 20) + Data([0x11, 0x00, 0x22, 0x00]))
    check(VoicePCM.consumeWavHeader(buffer: &buf, decided: &decided) && decided && buf == Data([0x11, 0x00, 0x22, 0x00]),
          "pcm: WAV header is dropped once 44 bytes arrive")
    buf = Data([0x01, 0x00, 0x02, 0x00])
    decided = false
    check(VoicePCM.consumeWavHeader(buffer: &buf, decided: &decided) && decided && buf == Data([0x01, 0x00, 0x02, 0x00]),
          "pcm: raw PCM is not treated as WAV")
    check(VoicePCM.tailSilence.count % 2 == 0 && VoicePCM.tailSilence.count > 0, "pcm: tail silence is whole frames")
    check(abs(VoicePCM.duration(VoicePCM.tailSilence) - Double(VoicePCM.tailSilenceMilliseconds) / 1000) < 0.001,
          "pcm: tail silence is 120 ms")
    check(VoicePCM.level(VoicePCM.tailSilence) == 0, "pcm: tail silence meters as silence")
}

private func sentenceSplitterTests() {
    var buf = "Hello. How are you? Fine"
    check(SentenceSplitter.pull(from: &buf, flush: false) == ["Hello.", "How are you?"], "sentences: two complete, remainder held")
    check(buf == "Fine", "sentences: incomplete stays in the buffer")
    check(SentenceSplitter.pull(from: &buf, flush: true) == ["Fine"], "sentences: flush takes the rest")
    buf = "Wait."
    check(SentenceSplitter.pull(from: &buf, flush: false).isEmpty && buf == "Wait.", "sentences: trailing period waits for more unless flushed")
    buf = "Wait."
    check(SentenceSplitter.pull(from: &buf, flush: true) == ["Wait."], "sentences: flush keeps the last period")
    buf = ""
    check(SentenceSplitter.pull(from: &buf, flush: true).isEmpty, "sentences: empty flush")
}

private func voiceSpeakGateTests() {
    var g = VoiceSpeakGate()
    g.beginSpeaking()
    check(g.stop() == true, "speak gate: stopping a playing line resumes music")
    g = VoiceSpeakGate()
    g.beginSpeaking()
    g.beginReplace()
    check(g.stop() == false, "speak gate: replacing a line does not resume music in between")
    g.beginSpeaking()
    check(g.isSpeaking && !g.replacing, "speak gate: the new line is now speaking")
    g.finished()
    check(!g.isSpeaking && !g.replacing, "speak gate: finished is idle")
    g = VoiceSpeakGate()
    check(g.stop() == false, "speak gate: stop while idle does not resume music")
}

private func voiceStateTests() {
    func r(_ st: AIStage?, armed: Bool = false, speaking: Bool = false, typing: Bool = false) -> VoiceState {
        VoiceState.resolve(stage: st, handsFreeArmed: armed, speaking: speaking, typing: typing)
    }
    check(r(nil) == .idle && r(.idle) == .idle, "voice state: nothing going on is idle")
    check(r(nil, armed: true) == .wakeWordArmed, "voice state: hands-free waiting is armed")
    check(r(.listening) == .listening && r(.transcribing, armed: true) == .listening, "voice state: capturing speech is listening")
    check(r(.listening, typing: true) == .idle && r(.listening, armed: true, typing: true) == .wakeWordArmed, "voice state: typing a request isn't listening")
    check([AIStage.thinking, .planning, .running].allSatisfy { r($0) == .thinking && r($0, armed: true) == .thinking }, "voice state: thinking, planning, running are thinking")
    check(r(.completed, speaking: true) == .speaking && r(nil, speaking: true) == .speaking, "voice state: her voice playing is speaking")
    check(r(.running, speaking: true) == .speaking, "voice state: speaking shows over thinking (it's what you hear)")
    check(r(.listening, speaking: true) == .listening, "voice state: listening wins over speaking (the mic is what matters)")
    check(r(.failed) == .error && r(.failed, armed: true) == .error, "voice state: a failed session is an error")
    check(r(.completed) == .idle && r(.cancelled, armed: true) == .wakeWordArmed && r(.needsApproval, armed: true) == .wakeWordArmed,
          "voice state: waiting on you or finished falls back to armed / idle")
    // Every combination resolves to something, and only these.
    var all = Set<VoiceState>()
    for st in [nil, AIStage.idle, .listening, .transcribing, .thinking, .planning, .running, .needsApproval, .completed, .failed, .cancelled] {
        for armed in [false, true] { for sp in [false, true] { for ty in [false, true] { all.insert(r(st, armed: armed, speaking: sp, typing: ty)) } } }
    }
    check(all == Set(VoiceState.allCases), "voice state: every state is reachable (\(all.count) of \(VoiceState.allCases.count))")
    check(VoiceState.idle.mood == nil && VoiceState.wakeWordArmed.mood == nil && VoiceState.listening.mood == .listening
          && VoiceState.thinking.mood == .thinking && VoiceState.speaking.mood == .speaking && VoiceState.error.mood == .idle, "voice state: ghost moods")
    check(VoiceState.allCases.filter(\.isActive) == [.listening, .thinking, .speaking, .error], "voice state: active states")
    check(VoiceState.allCases.allSatisfy { !$0.accessibilityLabel.isEmpty }, "voice state: every state has a VoiceOver label")
}

private func handsFreePolicyTests() {
    typealias P = HandsFreePolicy
    let ready = P.Inputs(enabled: true)
    check(P.shouldListen(ready), "hands-free: on, allowed and free listens")
    check(P.pause(P.Inputs(enabled: false)) == .off, "hands-free: off by default")
    var i = ready; i.micAuthorized = false
    check(P.pause(i) == .needsPermission, "hands-free: no microphone access, no listening")
    i = ready; i.speechAuthorized = false
    check(P.pause(i) == .needsPermission, "hands-free: no speech access, no listening")
    i = ready; i.screenLocked = true
    check(P.pause(i) == .screenLocked, "hands-free: paused while the screen is locked")
    i = ready; i.asleep = true
    check(P.pause(i) == .asleep, "hands-free: paused while asleep")
    // "Hey Kiki" interrupts her: the microphone stays open while she talks and while she works on a request.
    i = ready; i.kikiSpeaking = true
    check(P.shouldListen(i), "hands-free: \u{201C}Hey Kiki\u{201D} works while she is talking")
    i.inCooldown = true
    check(P.shouldListen(i), "hands-free: and right after she stops")
    i = ready; i.kikiSpeaking = true; i.lineHasWakePhrase = true
    check(P.pause(i) == .kikiSpeaking, "hands-free: never wakes to her own \u{201C}Hey Kiki\u{201D}")
    i = ready; i.inCooldown = true; i.lineHasWakePhrase = true
    check(P.pause(i) == .kikiSpeaking, "hands-free: nor to its echo just after")
    i = ready; i.lineHasWakePhrase = true
    check(P.shouldListen(i), "hands-free: listens again once that line is over")
    check(WakeWord.match("Just say Hey Kiki, then ask.") != nil && WakeWord.match("Playing Spotify.") == nil
          && WakeWord.match("It's 5:33 PM.") == nil, "hands-free: her ordinary replies don't count as the wake phrase")
    for st in [AIStage.thinking, .planning, .running] {
        i = ready; i.stage = st
        check(P.shouldListen(i), "hands-free: \u{201C}Hey Kiki\u{201D} interrupts a session that is \(st.rawValue)")
    }
    for st in [AIStage.listening, .transcribing, .needsApproval] {
        i = ready; i.stage = st
        check(P.pause(i) == .kikiBusy, "hands-free: paused while a session is \(st.rawValue)")
    }
    check(P.offersFollowUp(pausedByKiki: false, musicPlaying: false), "hands-free: follow-up in a quiet room")
    check(!P.offersFollowUp(pausedByKiki: true, musicPlaying: false), "hands-free: no follow-up that keeps music paused")
    check(!P.offersFollowUp(pausedByKiki: false, musicPlaying: true), "hands-free: no follow-up that pauses the music again")
    for st in [AIStage.idle, .completed, .failed, .cancelled] {
        i = ready; i.stage = st
        check(P.shouldListen(i), "hands-free: listens again once a session is \(st.rawValue)")
    }
    i = ready; i.inMeeting = true
    check(P.pause(i) == .inMeeting, "hands-free: paused during a video meeting")
    i = ready; i.backingOff = true
    check(P.pause(i) == .retrying, "hands-free: waits while retrying a busy microphone")
    // Mid-command: the microphone stays with the command even though the session is "listening".
    i = ready; i.stage = .transcribing; i.capturing = true; i.inMeeting = true
    check(P.shouldListen(i), "hands-free: a command being spoken isn't cut off")
    i.screenLocked = true
    check(P.pause(i) == .screenLocked, "hands-free: locking the screen ends even a command")
    i = ready; i.capturing = true; i.enabled = false
    check(P.pause(i) == .off, "hands-free: turning it off ends even a command")
    // The first reason given is the one a user would want to read.
    var many = P.Inputs(enabled: true, micAuthorized: false, kikiSpeaking: true, screenLocked: true, asleep: true, inMeeting: true,
                        lineHasWakePhrase: true)
    check(P.pause(many) == .needsPermission, "hands-free: missing access is reported first")
    many.micAuthorized = true
    check(P.pause(many) == .asleep, "hands-free: then sleep, lock, speaking, busy, meeting")
    check(P.Pause.off.explanation == "Off" && P.Pause.inMeeting.explanation.contains("meeting"), "hands-free: plain explanations")
    check(P.retryDelay(afterFailures: 0) == nil && P.retryDelay(afterFailures: 1) == 1 && P.retryDelay(afterFailures: 4) == 30
          && P.retryDelay(afterFailures: 5) == nil, "hands-free: retries back off, then stop")
    check(zip(P.retryDelays, P.retryDelays.dropFirst()).allSatisfy { $0 < $1 }, "hands-free: each retry waits longer")
    check(P.speakingCooldown > 0.3 && P.speakingCooldown < 2, "hands-free: cooldown is short")
    check(P.followUpWindow == 3, "hands-free: follow-up listen is 3 seconds")
    check(P.followUpWindow > P.speakingCooldown, "hands-free: follow-up is longer than the echo cooldown")
}

private func meetingPauseTests() {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let link = URL(string: "https://meet.example.com/abc")
    func m(_ startMin: Double, _ endMin: Double, link: URL? = link, allDay: Bool = false, declined: Bool = false, canceled: Bool = false) -> MeetingCandidate {
        MeetingCandidate(id: UUID().uuidString, title: "Sync", start: now.addingTimeInterval(startMin * 60), end: now.addingTimeInterval(endMin * 60),
                         isAllDay: allDay, isCanceled: canceled, isDeclined: declined, link: link)
    }
    typealias P = HandsFreePolicy
    check(P.meetingInProgress([m(-10, 20)], now: now), "hands-free meeting: a call in progress pauses")
    check(!P.meetingInProgress([m(5, 30)], now: now) && !P.meetingInProgress([m(-30, -1)], now: now), "hands-free meeting: not before or after")
    check(!P.meetingInProgress([m(-10, 20, link: nil)], now: now), "hands-free meeting: a block without a call link doesn't pause")
    check(!P.meetingInProgress([m(-10, 20, allDay: true)], now: now), "hands-free meeting: all-day events don't pause")
    check(!P.meetingInProgress([m(-10, 20, declined: true)], now: now) && !P.meetingInProgress([m(-10, 20, canceled: true)], now: now),
          "hands-free meeting: declined or cancelled calls don't pause")
    check(P.meetingInProgress([m(-10, 0)], now: now) == false && P.meetingInProgress([m(0, 10)], now: now), "hands-free meeting: start counts, end doesn't")
    check(P.nextMeetingChange([m(-10, 20), m(40, 70)], now: now) == now.addingTimeInterval(20 * 60), "hands-free meeting: wakes at the end of the call")
    check(P.nextMeetingChange([m(40, 70)], now: now) == now.addingTimeInterval(40 * 60), "hands-free meeting: wakes at the next start")
    check(P.nextMeetingChange([m(40, 70, link: nil), m(-90, -60)], now: now) == nil, "hands-free meeting: nothing to wait for")
}

private func voiceLevelTests() {
    typealias V = VoiceLevels
    let up = V.smooth(previous: 0, input: 1, dt: 0.05)
    let down = 1 - V.smooth(previous: 1, input: 0, dt: 0.05)
    check(up > 0.5 && up < 1, "levels: a syllable shows almost at once (\(up))")
    check(down > 0 && down < up / 2, "levels: falls slower than it rises (no flicker between words)")
    check(V.smooth(previous: 0.4, input: 0.4, dt: 0.1) == 0.4 && V.smooth(previous: 0.3, input: 0.9, dt: 0) == 0.3, "levels: steady stays, no time no change")
    check(V.smooth(previous: 0.5, input: 7, dt: 1) <= 1 && V.smooth(previous: 0.5, input: -3, dt: 1) >= 0 && V.smooth(previous: 0, input: .nan, dt: 1) == 0,
          "levels: clamped to 0…1, NaN is silence")
    var x = 0.0
    for _ in 0..<30 { x = V.smooth(previous: x, input: 0.8, dt: 1.0 / 15) }
    check(abs(x - 0.8) < 0.01, "levels: settles on the input")
    check(V.fromDecibels(-160) == 0 && V.fromDecibels(-50) == 0 && V.fromDecibels(-8) == 1 && V.fromDecibels(0) == 1, "levels: decibels map like the mic")
    check(V.fromDecibels(-29) > 0.4 && V.fromDecibels(-29) < 0.6 && V.fromDecibels(.nan) == 0 && V.fromDecibels(-.infinity) == 0, "levels: decibel midpoint, bad values")

    let quiet = V.barHeights(level: 0, count: 5), loud = V.barHeights(level: 1, count: 5)
    check(quiet.count == 5 && quiet.allSatisfy { abs($0 - 0.18) < 1e-9 }, "bars: silence rests on the floor, never flat-zero")
    check(loud.allSatisfy { $0 > 0.18 && $0 <= 1 } && loud[2] >= loud[0] && loud[2] >= loud[4], "bars: loud fills, centre highest")
    check(V.barHeights(level: 0.5, count: 7).reduce(0, +) < V.barHeights(level: 0.9, count: 7).reduce(0, +), "bars: louder is taller")
    check(V.barHeights(level: 1, count: 0).isEmpty && V.barHeights(level: 1, count: 1).count == 1, "bars: zero and one bar")
    for phase in stride(from: 0.0, through: 6.0, by: 0.37) {
        let wide = V.barHeights(level: 0.8, count: 31, phase: phase, variation: 0.4)
        if !wide.allSatisfy({ $0 >= 0.18 && $0 <= 1 }) { check(false, "bars: wide waveform stays in range at phase \(phase)"); break }
    }
    let wide = V.barHeights(level: 0.8, count: 31, phase: 1, variation: 0.4), narrow = V.barHeights(level: 0.8, count: 31, phase: 1)
    func spread(_ a: [Double]) -> Double { (a.max() ?? 0) - (a.min() ?? 0) }
    check(spread(wide) > spread(narrow), "bars: more variation for the wide listening waveform")
    let env = stride(from: 0.0, to: 5, by: 0.013).map(V.speakingEnvelope)
    check(env.allSatisfy { $0 >= 0.25 - 1e-9 && $0 <= 0.75 + 1e-9 } && spread(env) > 0.3, "bars: synthetic speaking envelope moves within 0.25…0.75")
    check(V.shimmerOffsets(count: 5) == [0, 0.2, 0.4, 0.6, 0.8] && V.shimmerOffsets(count: 1) == [0] && V.shimmerOffsets(count: 0).isEmpty, "bars: shimmer travels left to right")
    check(V.breathRest < V.breathPeak && V.breathPeak < 0.5 && V.breathPeriod >= 2.5, "bars: armed breathing is low and slow")
    check(V.maxUpdateRate <= 30, "bars: no more than 30 updates a second")
}

private func listeningLayoutTests() {
    typealias L = ListeningLayout
    var s = AISnapshot(); s.stage = .listening
    check(L.handles(s), "listening panel: claims listening")
    s.typing = true
    check(!L.handles(s) && L.hint(for: s) == nil, "listening panel: typing keeps today's card")
    for st in [AIStage.idle, .planning, .running, .needsApproval, .completed, .failed, .cancelled] {
        var x = AISnapshot(); x.stage = st
        if L.handles(x) || L.hint(for: x) != nil { check(false, "listening panel: leaves \(st.rawValue) to the answer cards"); return }
    }
    check(true, "listening panel: leaves other stages to the answer cards")

    func snap(_ st: AIStage, _ t: String) -> AISnapshot { var x = AISnapshot(); x.stage = st; x.transcript = t; return x }
    let empty = L.hint(for: snap(.listening, ""))!
    let short = L.hint(for: snap(.transcribing, "What time is it"))!
    let long = L.hint(for: snap(.transcribing, String(repeating: "remind me to send the slides tomorrow ", count: 10)))!
    let think = L.hint(for: snap(.thinking, "What time is it"))!
    let thinkLong = L.hint(for: snap(.thinking, String(repeating: "remind me to send the slides tomorrow ", count: 10)))!
    check(Set([empty.width, short.width, long.width, think.width, thinkLong.width]) == [L.width], "listening panel: one width through listening and thinking (no sideways jump)")
    check(empty.contentHeight == short.contentHeight && short.contentHeight == think.contentHeight, "listening panel: one line of words keeps the same height into thinking")
    check(long.contentHeight == CGFloat(L.maxListeningLines) * L.lineHeight + L.bodyAdjust, "listening panel: long speech caps at three lines")
    check(thinkLong.contentHeight == CGFloat(L.maxThinkingLines) * L.lineHeight + L.bodyAdjust, "listening panel: the question caps at two lines while thinking")
    check(L.lines(for: snap(.transcribing, "   ")) == 1, "listening panel: blank words count as one line")
    // More compact than the card it replaced, at every transcript length; AISizing now defers to it.
    for t in ["", "What time is it", String(repeating: "word ", count: 40)] {
        // The old listening card: 440 wide, 36 + 16 per transcript line (up to 3), before AISizing routed here.
        let oldLines = t.isEmpty ? 1 : min(3, Int((Double(t.count) / 58).rounded(.up)))
        let old = AISizeHint(contentHeight: 36 + CGFloat(oldLines) * 16, width: 440), new = L.hint(for: snap(.transcribing, t))!
        if !(new.width < old.width && new.contentHeight <= old.contentHeight) {
            check(false, "listening panel: smaller than the old card for \(t.count) characters"); return
        }
    }
    check(true, "listening panel: smaller than the old listening card")
    check(AISizing.hint(for: snap(.transcribing, "What time is it")) == L.hint(for: snap(.transcribing, "What time is it")), "listening panel: AISizing uses its size")
}

private func wakePhraseTests() {
    // The brief's phrases, including a question in the same breath.
    check(WakeWord.match("Hi Kiki") == "" && WakeWord.match("hi kiki.") == "", "wake: Hi Kiki")
    check(WakeWord.match("Hey Kiki, what's this?") == "what's this?", "wake: Hey Kiki, what's this? keeps the question")
    check(WakeWord.match("Hey Kiki what time is it") == "what time is it", "wake: same-breath question without a comma")
    check(WakeWord.match("Hi Kiki, what time is it?") == "what time is it?", "wake: Hi Kiki with a question")
    check(WakeWord.match("so I said hey kiki what's the weather") == "what's the weather", "wake: mid-sentence wake phrase")
    check(WakeWord.match("hey kiki hey kiki stop") == "stop", "wake: the last wake phrase starts the command")
    check(WakeWord.match("what time is it") == nil && WakeWord.match("hey there") == nil, "wake: no wake phrase, nothing")
    check(WakeWord.match("Hey KG play another music") == "play another music", "wake: Kiki heard as KG")
    check(WakeWord.match("buy a kg of rice") == nil && WakeWord.match("Hey Siri play music") == nil, "wake: a weight and another assistant don't wake her")
}

private func quickAnswerTests() {
    typealias Q = QuickAnswer
    for t in ["What time is it?", "what's the time", "Hey Kiki, what time is it now?", "time please", "What time is it right now",
              "Kiki what's the current time", "can you tell me the time"] {
        if Q.kind(t) != .time { check(false, "quick answer: '\(t)' is the time"); return }
    }
    check(true, "quick answer: time questions")
    check(Q.kind("What's the date today?") == .date && Q.kind("what is today's date") == .date, "quick answer: date questions")
    check(Q.kind("What day is it?") == .day && Q.kind("what day is today") == .day, "quick answer: day questions")
    check(Q.kind("what's the date and time") == .timeAndDate, "quick answer: both")
    for t in ["what time is the meeting", "set a timer", "time to go home", "what day is Christmas this year",
              "remind me at the time of lunch", "", "summarize this folder"] {
        if Q.kind(t) != nil { check(false, "quick answer: '\(t)' goes to the model"); return }
    }
    check(true, "quick answer: anything more goes to the usual path")
    check(Q.answer("what time is it in Tokyo")?.contains("Tokyo") == true, "quick answer: time in Tokyo stays local")
    let now = Date(timeIntervalSince1970: 1_796_434_440)   // Sat 5 Dec 2026 01:34 UTC
    let us = Locale(identifier: "en_US"), utc = TimeZone(identifier: "UTC")!
    let time = Q.answer("what time is it", now: now, locale: us, timeZone: utc) ?? ""
    let date = Q.answer("what's the date", now: now, locale: us, timeZone: utc) ?? ""
    check(time.hasPrefix("It's 1:34") && time.hasSuffix("AM."), "quick answer: says the time plainly (\(time))")
    check(date.contains("Saturday") && date.contains("December") && date.contains("2026"), "quick answer: says the date plainly (\(date))")
    check(Q.answer("what day is it", now: now, locale: us, timeZone: utc) == "It's Saturday.", "quick answer: says the day")
    check(Q.answer("tell me a joke", now: now) == nil, "quick answer: nothing for other questions")
    // Kiki's persona: friendly, factual, short. Never flirty or poetic.
    let persona = KikiPersona.voiceStyle.lowercased()
    check(!persona.contains("playful") && persona.contains("never flirt") && persona.contains("answer only what"), "persona: friendly and factual, never flirty")
    check(KikiPersona.voiceStyle.contains("Misbah Ansari") && ChatPrompt.instructions.contains("Misbah Ansari"), "persona: still knows its maker")
    check(ChatPrompt.instructions.contains("closing remark"), "persona: no closing remarks after the answer")
}

/// /api/chat first-token race: a fast reply must not wait for the timer; a silent or failing stream falls back.
func chatRaceTests() async {
    func stream(_ parts: [String], firstDelay: Double = 0, gap: Double = 0, failAfter: Int? = nil) -> @Sendable () -> AsyncThrowingStream<String, Error> {
        { AsyncThrowingStream { cont in
            let t = Task {
                if firstDelay > 0 { try? await Task.sleep(nanoseconds: UInt64(firstDelay * 1e9)) }
                for (i, p) in parts.enumerated() {
                    if Task.isCancelled { cont.finish(throwing: CancellationError()); return }
                    if let failAfter, i == failAfter { cont.finish(throwing: URLError(.networkConnectionLost)); return }
                    if i > 0, gap > 0 { try? await Task.sleep(nanoseconds: UInt64(gap * 1e9)) }
                    cont.yield(p)
                }
                if let failAfter, failAfter >= parts.count { cont.finish(throwing: URLError(.networkConnectionLost)); return }
                cont.finish()
            }
            cont.onTermination = { _ in t.cancel() }
        } }
    }
    func timed(_ timeout: Double, _ s: @escaping @Sendable () -> AsyncThrowingStream<String, Error>) async -> (String?, Double) {
        let t0 = Date()
        let r = await ChatRace.collect(firstTokenTimeout: timeout, stream: s)
        return (r, Date().timeIntervalSince(t0))
    }

    var (r, secs) = await timed(3, stream(["Hello", " there."]))
    check(r == "Hello there." && secs < 0.5, "chat race: fast reply returns at once, not after the 3s timer")
    (r, secs) = await timed(ChatRequest.firstTokenTimeout, stream(["Hi."], firstDelay: 0.05))
    check(r == "Hi." && secs < 1, "chat race: real 8s timeout doesn't delay a 50ms reply")
    (r, secs) = await timed(0.3, stream(["A", "B", "C"], firstDelay: 0.05, gap: 0.2))
    check(r == "ABC" && secs > 0.4 && secs < 1.5, "chat race: once a token arrived, a reply longer than the timer still finishes")
    (r, secs) = await timed(0.2, stream(["late"], firstDelay: 1.0))
    check(r == nil && secs < 0.6, "chat race: no first token in time falls back at the timeout")
    (r, secs) = await timed(3, stream(["x"], failAfter: 0))
    check(r == nil && secs < 0.5, "chat race: error before the first token falls back at once")
    (r, _) = await timed(3, stream(["Partial", " answer"], failAfter: 2))
    check(r == "Partial answer", "chat race: error after tokens keeps what arrived")
    (r, secs) = await timed(3, stream([]))
    check(r == "" && secs < 0.5, "chat race: empty stream ends at once (caller treats empty as fallback)")
    // The server sends a tool call only once it is whole and holds back the last words of text, so its first event can
    // take 6 s; with no on-device model there is nothing to fall back to, so it waits longer still.
    check(ChatRequest.firstTokenTimeout == 8, "chat race: first-token timeout is 8s")
    check(ChatRequest.firstTokenTimeout(onDeviceFallback: true) == 8 && ChatRequest.firstTokenTimeout(onDeviceFallback: false) == 20,
          "chat race: waits longer when there is no on-device fallback")

    // The model thinks before it answers: a server that has taken the request is waited for longer than a silent one.
    func turn(thinksFor: Double, answersAfter: Double?, _ timeout: Double, _ thinking: Double) async -> (ChatTurn?, Double) {
        let t0 = Date()
        let r = await ChatRace.collectTurn(firstTokenTimeout: timeout, thinkingTimeout: thinking) {
            AsyncThrowingStream { cont in
                let t = Task {
                    if let answersAfter { try? await Task.sleep(nanoseconds: UInt64(answersAfter * 1e9)); cont.yield(.thinking) }
                    try? await Task.sleep(nanoseconds: UInt64(thinksFor * 1e9))
                    cont.yield(.text("42"))
                    cont.finish()
                }
                cont.onTermination = { _ in t.cancel() }
            }
        }
        return (r, Date().timeIntervalSince(t0))
    }
    var (t, took) = await turn(thinksFor: 0.6, answersAfter: 0, 0.2, 1.5)
    check(t?.text == "42" && took < 1.2, "thinking: an answer that takes thought is waited for")
    check((t?.firstWord ?? 0) > 0.5 && (t?.firstWord ?? 9) < 1.2, "thinking: and the wait for the first word is measured")
    (t, took) = await turn(thinksFor: 0.6, answersAfter: nil, 0.2, 1.5)
    check(t == nil && took < 0.5, "thinking: a silent server still isn't")
    (t, took) = await turn(thinksFor: 3, answersAfter: 0, 0.2, 0.6)
    check(t == nil && took > 0.5 && took < 1.2, "thinking: but not for ever")
    (t, took) = await turn(thinksFor: 0.4, answersAfter: 0, 0.2, 0)
    check(t == nil && took < 0.4, "thinking: only where it is asked for")
    let asked = (try? JSONSerialization.jsonObject(with: ChatRequest.body(prompt: "hi"))) as? [String: Any]
    check(asked?["waits"] as? Int == 25 && ChatRequest.thinkingTimeout == 25, "thinking: the server is told how long the app waits")
    check(ChatRequest.thinkingTimeout < 30, "thinking: shorter than the connection's own limit of 30 s without a byte")
}

/// "Play another music": she asks which, waits for the answer, and plays that.
func musicChoiceTests() {
    for s in ["play another music", "Play another music.", "play another song", "Hey Kiki, play another music", "play some other music",
              "play a different song", "play something else", "change the song", "change the music", "can you play another song please",
              "put on another song", "play another", "another song", "something else", "i don't like this song"] {
        check(MusicChoice.isVagueChange(s), "music choice: vague change “\(s)”")
    }
    for s in ["next song", "skip", "play music", "play Blinding Lights", "play another song by Arijit Singh", "play new york state of mind",
              "another one bites the dust", "pause the music", "what time is it", "change it to formal"] {
        check(!MusicChoice.isVagueChange(s), "music choice: not vague “\(s)”")
    }
    check(MusicChoice.isVagueChange(MusicChoice.question) == false, "music choice: her question isn't a request")
    check(HandsFreePolicy.asksQuestion(MusicChoice.question), "music choice: her question is waited on")

    func play(_ s: String, _ q: String) { check(MusicChoice.answer(s) == .play(q), "music choice: “\(s)” plays \(q) (got \(MusicChoice.answer(s)))") }
    play("Arijit Singh.", "arijit singh")
    play("something by Arijit Singh", "arijit singh")
    play("play Blinding Lights", "blinding lights")
    play("how about some lofi", "lofi")
    play("um, romantic songs please", "romantic songs")
    play("something romantic", "romantic")
    for s in ["anything", "you pick", "surprise me", "play something", "the next one", "any song", "play some music"] {
        check(MusicChoice.answer(s) == .next, "music choice: “\(s)” skips (got \(MusicChoice.answer(s)))")
    }
    for s in ["never mind", "Nothing.", "leave it", "no thanks"] {
        check(MusicChoice.answer(s) == .keep, "music choice: “\(s)” keeps the song")
    }
    for s in ["what time is it", "pause the music", "set a timer for 5 minutes", "open Safari", "yes", "who sang this"] {
        check(MusicChoice.answer(s) == .unrelated, "music choice: “\(s)” is a new request (got \(MusicChoice.answer(s)))")
    }

    check(MusicChoice.asksWhatToPlay("What kind of music would you like next?"), "music choice: the model's question is recognised")
    check(MusicChoice.asksWhatToPlay("Sure. Which song should I play?"), "music choice: which song")
    check(!MusicChoice.asksWhatToPlay("Should I save that as a reminder, or as a note in Apple Notes?"), "music choice: other questions aren't about music")
    check(!MusicChoice.asksWhatToPlay("Playing that song now."), "music choice: a statement isn't a question")

    typealias P = HandsFreePolicy
    check(P.offersFollowUp(pausedByKiki: true, musicPlaying: false, asking: true), "hands-free: a question is waited on with the music paused")
    check(P.offersFollowUp(pausedByKiki: false, musicPlaying: true, asking: true), "hands-free: a question is waited on over music")
    check(P.asksQuestion("What would you like to hear?  "), "question: trailing space")
    check(P.asksQuestion("Did you mean “Blinding Lights?”"), "question: closing quote")
    check(!P.asksQuestion("Playing Spotify."), "question: statement")
    check(!P.asksQuestion("You asked what time? It is five."), "question: only the end counts")
    check(P.answerWindow > P.followUpWindow, "question: more time to answer than to add something")
}
