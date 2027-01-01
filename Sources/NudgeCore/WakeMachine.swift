import Foundation

/// Tells a voice from the room's own noise.
///
/// Levels run from 0 to 1 over -55 to -10 dB, so "this much louder" is a difference: a voice has to stand about 6 dB above
/// the room. In a quiet room, where the noise is close to 0, a factor keeps her more sensitive than that.
public struct SpeechGate: Equatable, Sendable {
    /// Nothing quieter than this is a voice.
    public static let minimum = 0.018
    /// 6 dB on the level scale.
    public static let margin = 6.0 / 45
    /// A room louder than this isn't learned: she would stop hearing anybody in it.
    public static let loudestRoom = 0.5

    /// Speech has pauses. Sound without a single one in two stretches this long is a fan or an air conditioner.
    public static let stretch: TimeInterval = 4

    /// How loud the room is when nobody speaks.
    public private(set) var floor = 0.01
    /// The quietest moment of this stretch and of the one before it.
    private var lowest = 1.0, lowestBefore = 0.0
    private var stretched: TimeInterval = 0

    public init() {}

    public var threshold: Double { max(Self.minimum, min(floor * 2.5, floor + Self.margin)) }

    /// Whether this moment of sound stands out from the room. With `learn` it also teaches the room's noise: slowly when the
    /// room gets louder, quickly when it goes quiet again.
    public mutating func hears(_ level: Double, for seconds: TimeInterval, learn: Bool) -> Bool {
        learnSteadyNoise(level, for: seconds)
        if level > threshold { return true }
        if learn {
            let settle = level < floor ? 0.5 : 4.0
            floor += (min(level, Self.loudestRoom) - floor) * (1 - exp(-max(0, seconds) / settle))
        }
        return false
    }

    /// A fan that starts louder than the threshold would otherwise count as a voice for as long as it runs, and keep
    /// speech recognition working all day.
    private mutating func learnSteadyNoise(_ level: Double, for seconds: TimeInterval) {
        lowest = min(lowest, level)
        stretched += max(0, seconds)
        guard stretched >= Self.stretch else { return }
        let steady = min(lowest, lowestBefore)
        lowestBefore = lowest
        lowest = 1
        stretched = 0
        if steady > threshold { floor = min(steady, Self.loudestRoom) }
    }
}

/// Hears "Hey Kiki" and the command after it.
///
/// Fed with sound levels and recognised text, it says when to start a recognition request, when to ask the request for its
/// final text, and when a command is over. It holds no sound and has no clock: every call is given the time, in seconds.
public struct WakeMachine: Sendable {
    public enum Effect: Equatable, Sendable {
        /// Start a recognition request. Give it the kept sound from this time on, then the live sound.
        case open(since: TimeInterval)
        /// Give the request no more sound: its final text is wanted now.
        case askForFinal
        /// Drop the request.
        case close
        /// Kiki is listening to you from here.
        case wake
        /// The command so far.
        case partial(String)
        /// The finished command ("" when nothing was said).
        case command(String)
    }

    /// What made her listen.
    public enum Start: Equatable, Sendable {
        case wakePhrase
        /// Right after a reply, without the wake phrase.
        case followUp
        /// The shortcut or the mic button.
        case direct
    }

    // MARK: Timing

    /// A pause this long begins a new utterance.
    public static let pause: TimeInterval = 0.4
    /// Sound from just before an utterance, so its first consonant isn't clipped.
    public static let lead: TimeInterval = 0.35
    /// Quiet for this long without the wake phrase: ask for the final text. (Dropping the request here instead would throw
    /// away a "Hey Kiki" the recogniser was still working on.)
    public static let quietBeforeFinal: TimeInterval = 1.0
    /// How long that final text may take. Speech in the meantime is kept for the next request.
    public static let finalWait: TimeInterval = 4
    /// After just "Hey Kiki": how long she waits for the command.
    public static let waitForCommand: TimeInterval = 7
    /// After the shortcut or the mic button.
    public static let waitForDirect: TimeInterval = 12
    /// After the shortcut or the mic button: when nothing has stood out from the room by now, all of it is read. With a quiet
    /// microphone or a loud room you would otherwise be talking to nobody.
    public static let listenAnyway: TimeInterval = 1
    /// The longest command after "Hey Kiki" (the shortcut has no limit).
    public static let longestCommand: TimeInterval = 30
    /// Letting go of the shortcut tends to come a moment before the last word is over.
    public static let trailing: TimeInterval = 0.2
    /// How long the last word may take to be recognised once you are done.
    public static let lastWordWait: TimeInterval = 0.9

    /// Whether a command is over: its text has settled and the room has gone quiet, or the text has settled for twice as
    /// long and the sound is only background noise.
    public static func isOver(_ text: String, settled: TimeInterval, quiet: TimeInterval) -> Bool {
        let wait = text.last.map { ".?!".contains($0) } ?? false ? 0.75 : 1.15
        return settled > wait && (quiet > 0.45 || settled > wait * 2)
    }

    /// Whether to stop waiting for someone who hasn't said anything. Not while they are just starting to speak.
    public static func gaveUp(waited: TimeInterval, patience: TimeInterval, quiet: TimeInterval) -> Bool {
        waited > patience && (quiet > 1.2 || waited > patience + 4)
    }

    // MARK: State

    private struct Request: Sendable {
        var at: TimeInterval
        var hasText = false
        /// It contains the wake phrase (later ones are pure command).
        var hasWake = false
        /// Its last text that had the wake phrase in it.
        var wakeText = ""
        var finalAskedAt: TimeInterval?
    }

    private struct Capture: Sendable {
        var start: Start
        var at: TimeInterval
        var patience: TimeInterval
        /// The shortcut is held down: silence doesn't end the command, letting go does.
        var holding = false
        /// Stretches already finished, and the one being recognised.
        var committed = ""
        var latest = ""
        var lastChange: TimeInterval
        /// Done speaking: when to ask for the final text, and when to stop waiting for it.
        var askAt: TimeInterval?
        var endBy: TimeInterval?

        var text: String { [committed, latest].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    public private(set) var gate = SpeechGate()
    private var request: Request?
    private var capture: Capture?
    private var lastLoud = -Double.infinity
    private var utteranceStart = 0.0
    /// Sound before this has been dealt with and is not given to a request again.
    private var consumedUntil = 0.0
    /// Speech that began when no request could be started for it.
    private var unheardSince: TimeInterval?
    private var holdOffUntil = 0.0
    /// Requests in a row that stopped at once without hearing anything (the recogniser isn't working).
    public private(set) var failures = 0

    public init() {}

    public var isCapturing: Bool { capture != nil }
    /// What started the current listen, or nil while she is only waiting for "Hey Kiki".
    public var captureStart: Start? { capture?.start }
    /// The request is being dictated to her with the shortcut or the mic button.
    public var isDictating: Bool { capture?.start == .direct }
    public var hasRequest: Bool { request != nil }
    /// What has been said so far.
    public var command: String { capture?.text ?? "" }
    /// How long nobody has spoken.
    public func quiet(at now: TimeInterval) -> TimeInterval { now - lastLoud }

    // MARK: Sound

    /// The microphone delivered `seconds` of sound, ending now.
    public mutating func sound(_ level: Double, for seconds: TimeInterval, at now: TimeInterval) -> [Effect] {
        let loud = gate.hears(level, for: seconds, learn: request == nil)
        if loud {
            if now - lastLoud > Self.pause { utteranceStart = now }
            lastLoud = now
        }
        guard let r = request else {
            let stoodOut = loud || unheardSince != nil
            guard stoodOut || capture.map({ $0.start == .direct && now - $0.at >= Self.listenAnyway }) == true else { return [] }
            guard now >= holdOffUntil else {
                if loud, unheardSince == nil { unheardSince = utteranceStart }
                return []
            }
            return open(since: stoodOut ? (unheardSince ?? utteranceStart) - Self.lead : consumedUntil, at: now)
        }
        if let asked = r.finalAskedAt {
            if loud, unheardSince == nil { unheardSince = utteranceStart }
            guard capture == nil, now - asked > Self.finalWait else { return [] }
            request = nil
            return [.close]
        }
        if capture != nil { return closing(at: now) }   // `tick` decides when a command is over
        if now - lastLoud > Self.quietBeforeFinal { return askForFinal(at: now) }
        if now - r.at > HandsFreePolicy.wakeWindow {
            // Sound that never stops (music, a long chat). Start over, so the next "Hey Kiki" isn't buried in old text, and
            // give the new request the last moment again, so one on the boundary isn't cut in half.
            consumedUntil = max(consumedUntil, now - HandsFreePolicy.wakeWindowOverlap)
            return [.close] + open(since: consumedUntil, at: now)
        }
        return []
    }

    // MARK: Text

    /// The request's text so far. `others`: the recogniser's other readings of it, best first.
    public mutating func text(_ best: String, others: [String] = [], isFinal: Bool = false, at now: TimeInterval) -> [Effect] {
        guard var r = request, !best.isEmpty else { return [] }
        r.hasText = true
        defer { request = r }
        let afterWake = WakeWord.match(best)
        defer { if afterWake != nil { r.wakeText = best } }

        guard var c = capture else {
            guard let tail = afterWake ?? (isFinal ? WakeWord.match(otherReadings: others, of: best) : nil) else { return [] }
            capture = Capture(start: .wakePhrase, at: now, patience: Self.waitForCommand, latest: tail, lastChange: now)
            r.hasWake = true
            return tail.isEmpty ? [.wake] : [.wake, .partial(tail)]
        }

        let next: String
        if r.hasWake, let tail = afterWake {
            next = tail   // the same breath: what follows the wake phrase
        } else if r.hasWake {
            // After a pause the recogniser starts its text over, without the wake phrase: that is the command.
            // (A correction of the same words keeps its first word; leave what we had.)
            guard Self.firstWord(best) != Self.firstWord(r.wakeText) else { return [] }
            r.hasWake = false
            if !c.latest.isEmpty { c.committed = c.text; c.latest = "" }
            next = best
        } else {
            next = afterWake ?? best
            if TranscriptStitcher.startsNewStretch(previous: c.latest, next: next) { c.committed = c.text }
        }
        guard next != c.latest else { capture = c; return [] }
        c.latest = next
        c.lastChange = now
        capture = c
        return [.partial(c.text)]
    }

    private static func firstWord(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map(String.init) ?? ""
    }

    /// The request is over: it gave its final text, or the recogniser stopped.
    public mutating func ended(at now: TimeInterval) -> [Effect] {
        guard let r = request else { return [] }
        request = nil
        failures = !r.hasText && now - r.at < 1 ? failures + 1 : 0
        holdOffUntil = now + min(5, 0.1 * pow(2, Double(failures)))
        // One that heard nothing is tried again with the same sound; one that produced words has used it.
        let used = r.hasText && r.finalAskedAt == nil
        guard var c = capture else {
            if used { consumedUntil = max(consumedUntil, now - HandsFreePolicy.wakeWindowOverlap) }
            return [.close]
        }
        if used { consumedUntil = now }
        if !c.latest.isEmpty { c.committed = c.text; c.latest = "" }
        capture = c
        return [.close] + (c.endBy != nil ? finish(at: now) : [])
    }

    // MARK: Listening to a command

    /// Listen without the wake phrase. Sound from before `since` is not part of it (her own voice, or whatever was said
    /// before the shortcut was pressed).
    public mutating func begin(_ start: Start, patience: TimeInterval, holding: Bool = false, since: TimeInterval,
                               at now: TimeInterval) -> [Effect] {
        guard capture == nil else { return [] }
        let hadRequest = request != nil
        request = nil
        capture = Capture(start: start, at: now, patience: patience, holding: holding, lastChange: now)
        consumedUntil = since
        holdOffUntil = now
        unheardSince = lastLoud > since ? since : nil   // you were quicker than she was
        return (hadRequest ? [.close] : []) + [.wake]
    }

    /// The shortcut was only tapped: from here silence ends the command.
    public mutating func stopHolding(at now: TimeInterval) {
        guard capture?.holding == true else { return }
        capture?.holding = false
        capture?.lastChange = now
    }

    /// Call a few times a second while she listens.
    public mutating func tick(at now: TimeInterval) -> [Effect] {
        guard let c = capture else { return [] }
        if c.askAt != nil || c.endBy != nil { return closing(at: now) }
        if c.holding { return [] }
        let quiet = now - lastLoud
        if c.text.isEmpty {
            guard Self.gaveUp(waited: now - c.at, patience: c.patience, quiet: quiet) else { return [] }
            // Something was said and isn't recognised yet: ask for it before giving up.
            if let r = request, r.finalAskedAt == nil, lastLoud > c.at || c.start == .direct {
                capture?.endBy = now + Self.lastWordWait
                return askForFinal(at: now)
            }
            return finish(at: now)
        }
        guard Self.isOver(c.text, settled: now - c.lastChange, quiet: quiet)
            || (c.start != .direct && now - c.at > Self.longestCommand) else { return [] }
        return finish(at: now)
    }

    /// "Done", or the shortcut was let go: take what was said, the last word included.
    public mutating func finishNow(at now: TimeInterval) -> [Effect] {
        guard let c = capture, c.askAt == nil, c.endBy == nil else { return [] }
        capture?.holding = false
        let nothingToWaitFor = request == nil && (c.start != .direct || !c.text.isEmpty)
        if nothingToWaitFor { return finish(at: now) }
        capture?.askAt = now + Self.trailing
        return []
    }

    /// Take what was said right now (the microphone is gone).
    public mutating func finishAtOnce(at now: TimeInterval) -> [Effect] {
        capture == nil ? [] : finish(at: now)
    }

    /// Stop listening to the command and forget it.
    public mutating func cancel(at now: TimeInterval) -> [Effect] {
        guard capture != nil else { return [] }
        return end(at: now, holdOff: 0.3)
    }

    /// You are done speaking: ask for the final text once the last sound is in, then wait a moment for it.
    private mutating func closing(at now: TimeInterval) -> [Effect] {
        guard let c = capture else { return [] }
        if let ask = c.askAt {
            guard now >= ask else { return [] }
            capture?.askAt = nil
            if let r = request {
                capture?.endBy = now + Self.lastWordWait
                return r.finalAskedAt == nil ? askForFinal(at: now) : []
            }
            // Nothing stood out from the room's noise while the shortcut was down: read all of it once before giving up.
            capture?.endBy = now + Self.lastWordWait * 2
            return open(since: c.at - Self.lead, at: now) + askForFinal(at: now)
        }
        if let by = c.endBy, now >= by { return finish(at: now) }
        return []
    }

    // MARK: Parts

    private mutating func open(since: TimeInterval, at now: TimeInterval) -> [Effect] {
        request = Request(at: now)
        unheardSince = nil
        return [.open(since: max(since, consumedUntil))]
    }

    private mutating func askForFinal(at now: TimeInterval) -> [Effect] {
        request?.finalAskedAt = now
        consumedUntil = now
        return [.askForFinal]
    }

    private mutating func finish(at now: TimeInterval) -> [Effect] {
        let said = command.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        return end(at: now, holdOff: 0.6) + [.command(said)]
    }

    private mutating func end(at now: TimeInterval, holdOff: TimeInterval) -> [Effect] {
        let hadRequest = request != nil
        request = nil
        capture = nil
        unheardSince = nil
        consumedUntil = now
        holdOffUntil = now + holdOff
        return hadRequest ? [.close] : []
    }
}
