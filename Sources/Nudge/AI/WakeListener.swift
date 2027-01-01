import Foundation
import AVFoundation
import NudgeCore

/// Optional hands-free mode: listens, on this Mac only, for "Hey Kiki". Off by default. Push-to-talk uses it too, for the
/// one request you make (`VoiceCapture`).
///
/// The microphone stays open, but sound is only handed to the on-device recogniser while someone is speaking: a request
/// opens when the level stands clearly above the room's noise and is given the moment before it, so "Hey Kiki" isn't
/// clipped. After the wake phrase the same stream carries on as the command, so words said in the same breath are kept.
/// Nothing is stored and nothing leaves the Mac. Pauses while Kiki is in use.
///
/// While music plays on the speakers the recogniser would only hear the music, so the Mac's own sound is cancelled out
/// of the microphone (`wantsEchoCancellation`). That takes a different microphone setup. The new one is opened while the old
/// one goes on listening, so she is never deaf in between.
///
/// What to do when is decided in `WakeMachine`, which is tested; this class has the microphone and the recogniser.
@MainActor
final class WakeListener {
    /// Kiki is listening to you from here: show it.
    var onWake: () -> Void = {}
    /// The command so far.
    var onPartial: (String) -> Void = { _ in }
    var onLevel: (Double) -> Void = { _ in }
    /// Raw microphone RMS level while waiting (not capturing), used for speech barge-in over Kiki's voice.
    var onBargeInLevel: ((Double) -> Void)?
    /// The finished command ("" when nothing followed the wake phrase).
    var onCommand: (String) -> Void = { _ in }
    /// The microphone is open.
    var onOpened: () -> Void = {}
    /// The microphone couldn't be opened, or stopped and couldn't be opened again. In plain words.
    var onInterrupted: (String) -> Void = { _ in }
    /// After the shortcut or the mic button: she can't hear you, and waiting won't help. In plain words.
    var onTrouble: (String) -> Void = { _ in }

    /// Listening, or about to: the microphone may still be opening.
    private(set) var isRunning = false
    /// The microphone is open.
    private(set) var isLive = false
    /// Between the wake phrase (or the shortcut) and the end of the command.
    var isCapturing: Bool { machine.isCapturing }
    /// What started the current listen. Nil while she is only waiting for "Hey Kiki".
    var captureStart: WakeMachine.Start? { machine.captureStart }
    private(set) var lastHeard = ""
    /// For the developer state: how often the microphone was opened, changed over without a gap, and reopened in place.
    private(set) var starts = 0, changeovers = 0, reopens = 0

    /// Cancel the Mac's own sound out of the microphone. Takes effect with `matchEchoCancellation`.
    var wantsEchoCancellation = false { didSet { if !wantsEchoCancellation { echoUnstable = false } } }
    /// Echo cancellation is on in the microphone she listens with.
    var cancelsEcho: Bool { mic?.cancelsEcho ?? false }
    /// The microphone wouldn't work with echo cancellation: listen without it until the sound stops.
    private var echoUnstable = false
    private var echoToUse: Bool { wantsEchoCancellation && !echoUnstable }

    private var machine = WakeMachine()
    private let ring = Ring()
    private var request: SpeechRequest?
    private var ticker: Timer?
    private var lastLevelSent = Date.distantPast
    private var lastSoundAt: TimeInterval = 0
    /// How long the microphone has delivered nothing but zeros: it is muted, or blocked.
    private var blankFor: TimeInterval = 0
    /// The last command was started with the shortcut or the mic button.
    private var byHand = false
    /// No sound for this long isn't a quiet room any more.
    private static let silentAfter: TimeInterval = 5
    /// A follow-up asked for while the microphone was still opening.
    private var waitingFollowUp: TimeInterval?
    /// The wake beep is playing. Its sound is not treated as the user speaking.
    private var ignoreLevelsUntil: TimeInterval = 0

    /// The microphone she listens with, and the one that is to take its place.
    private var mic: MicStream?
    private var incoming: Incoming?
    private struct Incoming {
        let mic: MicStream
        let since: TimeInterval
        var delivered: TimeInterval = 0
        var readyAt: TimeInterval?
    }
    /// Times this Mac wouldn't open a second microphone next to the first. Then they are changed one after the other.
    private var failedChangeovers = 0

    private static var now: TimeInterval { Date.timeIntervalSinceReferenceDate }

    /// The last few seconds of sound, so a request opened mid-word (or after the one before it has finished) can be given
    /// the whole utterance from where it started.
    private final class Ring: @unchecked Sendable {
        static let length: TimeInterval = 8
        private let lock = NSLock()
        private var items: [(at: TimeInterval, buffer: AVAudioPCMBuffer)] = []
        private var request: SpeechRequest?
        private weak var source: MicStream?

        /// Only this microphone's sound is kept.
        func listen(to mic: MicStream) { lock.lock(); source = mic; lock.unlock() }

        func append(_ buffer: AVAudioPCMBuffer, from mic: MicStream) {
            let now = Date.timeIntervalSinceReferenceDate
            lock.lock(); defer { lock.unlock() }
            guard mic === source else { return }
            items.append((now, buffer))
            while let first = items.first, now - first.at > Self.length { items.removeFirst() }
            request?.append(buffer)
        }
        /// Hands over everything heard since `since`, then keeps feeding live sound (in order, under one lock).
        func feed(_ r: SpeechRequest, since: TimeInterval) {
            lock.lock(); defer { lock.unlock() }
            for item in items where item.at >= since { r.append(item.buffer) }
            request = r
        }
        func stopFeeding() { lock.lock(); request = nil; lock.unlock() }
        func clear() { lock.lock(); items = []; request = nil; source = nil; lock.unlock() }
    }

    // MARK: Opening and closing

    /// Opens the microphone, in the background: `onOpened` or `onInterrupted` follows. False: no access, or this Mac has no
    /// on-device recogniser.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        guard VoiceCapture.micStatus == .authorized, VoiceCapture.speechStatus == .authorized, VoiceCapture.recognizer() != nil else { return false }
        isRunning = true
        machine = WakeMachine()
        open(makeMicrophone(cancellingEcho: echoToUse))
        return true
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isLive = false
        waitingFollowUp = nil
        mic?.close(); mic = nil
        incoming?.mic.close(); incoming = nil
        ticker?.invalidate(); ticker = nil
        request?.cancel(); request = nil
        ring.clear()
        machine = WakeMachine()
    }

    /// No sound has come from the open microphone for a while. It should never happen, and would leave her deaf without a word.
    var hasGoneSilent: Bool { isLive && Self.now - lastSoundAt > Self.silentAfter }

    private func makeMicrophone(cancellingEcho: Bool) -> MicStream {
        ListenMic.holdMacMicrophone()
        let ring = self.ring
        return MicStream(cancellingEcho: cancellingEcho, onSound: { [weak self] mic, sound in
            ring.append(sound.buffer, from: mic)
            let level = sound.level, seconds = sound.seconds, blank = sound.isBlank
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(level, for: seconds, blank: blank, from: mic) } }
        }, onEvent: { [weak self] mic, event in self?.happened(event, to: mic) })
    }

    private func open(_ m: MicStream) {
        mic = m
        isLive = false
        blankFor = 0
        starts += 1
        ring.listen(to: m)
        m.open()
    }

    private func happened(_ event: MicStream.Event, to m: MicStream) {
        guard isRunning else { return }
        switch event {
        case .opened:
            guard m === mic else { return }   // the one taking its place has to deliver sound first
            isLive = true
            lastSoundAt = Self.now
            onOpened()
            if let patience = waitingFollowUp { waitingFollowUp = nil; beginFollowUp(timeout: patience, since: Self.now) }
        case .reopened:
            reopens += 1
            Log.app.info("Hands-free: microphone setup changed, carrying on (\(self.reopens))")
        case .failed(let why):
            if m === incoming?.mic { incomingFailed() } else if m === mic { microphoneFailed(why) }
        }
    }

    /// The microphone she was listening with is gone.
    private func microphoneFailed(_ why: String) {
        let cancelledEcho = mic?.cancelsEcho ?? false
        mic = nil
        isLive = false
        if incoming != nil {
            considerChangeover()   // the new one takes over as soon as it delivers
        } else if cancelledEcho {
            echoUnstable = true
            Log.app.error("Hands-free: no microphone with echo cancellation (\(why, privacy: .public)), listening without it")
            open(makeMicrophone(cancellingEcho: false))
        } else {
            // Mid-command, hand over what was said so far first.
            perform(machine.finishAtOnce(at: Self.now))
            stop()
            onInterrupted(why)
        }
    }

    // MARK: Changing over

    /// Music started or stopped: change to a microphone with, or without, echo cancellation. The current one listens until
    /// the new one delivers sound. Never while you are giving a command.
    func matchEchoCancellation() {
        guard isLive, !isCapturing, let mic else { return }
        if let coming = incoming {
            if coming.mic.cancelsEcho == echoToUse { return }
            coming.mic.close()
            incoming = nil
        }
        guard mic.cancelsEcho != echoToUse else { return }
        let new = makeMicrophone(cancellingEcho: echoToUse)
        if failedChangeovers < 2 {
            incoming = Incoming(mic: new, since: Self.now)
            new.open()
        } else {
            // One after the other: a short gap, but still off the main thread.
            isLive = false
            self.mic = new
            starts += 1
            ring.listen(to: new)
            mic.close { new.open() }
        }
    }

    private func considerChangeover() {
        guard let coming = incoming else { return }
        let now = Self.now
        switch MicHandover.next(waited: now - coming.since, delivered: coming.delivered, ready: now - (coming.readyAt ?? now),
                                quiet: machine.quiet(at: now), capturing: isCapturing, oldIsGone: mic == nil) {
        case .wait: break
        case .giveUp:
            coming.mic.close()
            incomingFailed()
        case .takeOver:
            let old = mic
            mic = coming.mic
            incoming = nil
            isLive = true
            failedChangeovers = 0
            changeovers += 1
            lastSoundAt = now
            ring.listen(to: coming.mic)
            old?.close()
            Log.app.info("Hands-free: changed microphone without a gap (echo cancellation \(coming.mic.cancelsEcho ? "on" : "off", privacy: .public), \(self.changeovers))")
        }
    }

    private func incomingFailed() {
        guard let coming = incoming else { return }
        incoming = nil
        failedChangeovers += 1
        Log.app.error("Hands-free: the other microphone didn't start next to this one (\(self.failedChangeovers))")
        if mic == nil {   // and the old one is gone as well
            echoUnstable = echoUnstable || coming.mic.cancelsEcho
            open(makeMicrophone(cancellingEcho: false))
        } else if failedChangeovers >= 2 {
            matchEchoCancellation()
        } else if coming.mic.cancelsEcho {
            echoUnstable = true   // carry on as we are until the sound stops
        } else {
            // Echo cancellation works the processor hard: try again soon rather than leaving it on.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in MainActor.assumeIsolated { self?.matchEchoCancellation() } }
        }
    }

    // MARK: Listening

    private func heard(_ level: Double, for seconds: TimeInterval, blank: Bool, from m: MicStream) {
        guard isRunning else { return }
        let now = Self.now
        if m === incoming?.mic {
            if !blank { incoming?.delivered += seconds }
            if let coming = incoming, coming.readyAt == nil, coming.delivered >= MicHandover.settle { incoming?.readyAt = now }
            considerChangeover()
            return
        }
        guard m === mic else { return }
        lastSoundAt = now
        // (Echo cancellation may go fully quiet by itself.)
        blankFor = blank && !m.cancelsEcho ? blankFor + seconds : 0
        if blankFor > Self.silentAfter { giveUp(.microphoneSilent) }
        // The listening beep comes back through the microphone. It is not the user still talking.
        if now < ignoreLevelsUntil { return }
        perform(machine.sound(level, for: seconds, at: now))
        if isCapturing, Date().timeIntervalSince(lastLevelSent) > 1.0 / 15.0 {
            lastLevelSent = Date()
            onLevel(level)
        } else if !isCapturing, !blank {
            onBargeInLevel?(level)
        }
        if incoming != nil { considerChangeover() }
    }

    private func perform(_ effects: [WakeMachine.Effect]) {
        for effect in effects {
            switch effect {
            case .open(let since): openRequest(since: since)
            case .askForFinal:
                ring.stopFeeding()
                request?.endAudio()
            case .close:
                ring.stopFeeding()
                request?.cancel()
                request = nil
            case .wake:
                byHand = machine.isDictating
                startTicking()
                onWake()
            case .partial(let text): onPartial(text)
            case .command(let text):
                ticker?.invalidate(); ticker = nil
                // Nothing was understood because the microphone sent only zeros: say that, not "I didn't catch that".
                if text.isEmpty, byHand, blankFor > 1 { onTrouble(SpeechTrouble.microphoneSilent.message) } else { onCommand(text) }
            }
        }
    }

    private func openRequest(since: TimeInterval) {
        let r = SpeechRequest(punctuation: machine.isDictating, onReading: { [weak self] r, reading in
            guard let self, r === self.request else { return }   // an old request's late answer
            if !reading.text.isEmpty { self.lastHeard = reading.text }
            self.perform(self.machine.text(reading.text, others: reading.others, isFinal: reading.isFinal, at: Self.now))
        }, onEnd: { [weak self] r, trouble in
            guard let self, r === self.request else { return }
            self.perform(self.machine.ended(at: Self.now))
            // (One that wouldn't start may start the next time.)
            if let trouble, trouble != .recogniserDown || self.machine.failures > 2 { self.giveUp(trouble) }
        })
        request = r
        if let r { ring.feed(r, since: since) } else { perform(machine.ended(at: Self.now)) }
    }

    private func startTicking() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.hasGoneSilent { self.giveUp(.microphoneSilent) }
                self.perform(self.machine.tick(at: Self.now))
            }
        }
    }

    /// After Kiki finishes a reply: listen for a follow-up without requiring “Hey Kiki”. Sound from before `since` (her own
    /// voice) doesn't count; an answer that began right after it does.
    func beginFollowUp(timeout: TimeInterval = HandsFreePolicy.followUpWindow, since: TimeInterval) {
        guard isRunning, !isCapturing else { return }
        // "Listening" is only shown once it is true.
        guard isLive else { waitingFollowUp = timeout; return }
        perform(machine.begin(.followUp, patience: timeout, since: since, at: Self.now))
    }

    /// The shortcut or the mic button: what is said from now on is the request. With `holding`, until `finishNow`. False: the
    /// microphone isn't open.
    func beginDirect(holding: Bool) -> Bool {
        guard isLive, !isCapturing else { return false }
        // People start to speak as they press the key, not after it.
        perform(machine.begin(.direct, patience: WakeMachine.waitForDirect, holding: holding, since: Self.now - 0.2, at: Self.now))
        return true
    }

    /// The shortcut was only tapped, not held: silence ends the request.
    func stopHolding() { machine.stopHolding(at: Self.now) }

    /// The "Done" button while listening, or letting go of the shortcut.
    func finishNow() { perform(machine.finishNow(at: Self.now)) }

    /// You pressed the button and she can't hear you: stop and say why. What was already understood is kept.
    private func giveUp(_ trouble: SpeechTrouble) {
        guard machine.isDictating, machine.command.isEmpty else { return }
        Log.app.error("Dictation stopped: \(String(describing: trouble), privacy: .public)")
        cancelCapture()
        onTrouble(trouble.message)
    }

    /// The wake beep is about to play. For this long, microphone level is not read as speech.
    func ignoreOwnBeep(for seconds: TimeInterval) {
        ignoreLevelsUntil = Self.now + seconds
    }

    /// Forget the command being spoken. The microphone stays open.
    func cancelCapture() {
        waitingFollowUp = nil
        ticker?.invalidate(); ticker = nil
        perform(machine.cancel(at: Self.now))
    }
}
