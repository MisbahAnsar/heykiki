import Foundation
import AVFoundation
import Speech
import NudgeCore

/// Optional hands-free mode: listens, on this Mac only, for "Hey Kiki". Off by default.
///
/// The microphone stays open, but sound is only handed to the on-device recogniser while someone is speaking: a request
/// opens when the level stands clearly above the room's noise and is given the moment before it, so "Hey Kiki" isn't
/// clipped. After the wake phrase the same stream carries on as the command, so words said in the same breath are kept.
/// Nothing is stored and nothing leaves the Mac. Pauses while Kiki is in use.
///
/// While music plays on the speakers the recogniser would only hear the music, so the Mac's own sound is cancelled out
/// of the microphone first (`wantsEchoCancellation`).
@MainActor
final class WakeListener {
    /// The wake phrase was heard: show that Kiki is listening.
    var onWake: () -> Void = {}
    /// The command so far.
    var onPartial: (String) -> Void = { _ in }
    var onLevel: (Double) -> Void = { _ in }
    /// The finished command ("" when nothing followed the wake phrase).
    var onCommand: (String) -> Void = { _ in }
    /// The microphone changed (a headset connected) and listening could not be restarted on the new one.
    var onInterrupted: () -> Void = {}

    private(set) var isRunning = false
    /// Between the wake phrase and the end of the command.
    private(set) var isCapturing = false
    private(set) var lastHeard = ""
    private(set) var starts = 0
    /// Cancel the Mac's own sound out of the microphone. Takes effect at the next start (see `needsRestart`).
    var wantsEchoCancellation = false { didSet { if !wantsEchoCancellation { echoUnstable = false } } }
    /// Echo cancellation is on in the running microphone.
    private(set) var cancelsEcho = false
    var needsRestart: Bool { isRunning && echoCancellationToUse != startedForEcho }
    private var startedForEcho = false
    /// The microphone kept changing with echo cancellation on: listen without it until the sound stops.
    private var echoUnstable = false
    private var echoCancellationToUse: Bool { wantsEchoCancellation && !echoUnstable }
    /// Times the running microphone was reopened in place after its setup changed (developer diagnostics).
    private(set) var reopens = 0
    private var reopenLimiter = MicReopenLimiter()
    /// The hardware format the tap was installed with.
    private var tapFormat: AVAudioFormat?

    /// How long to wait for a command after just "Hey Kiki".
    private static let waitForCommand: TimeInterval = 7
    /// While capturing: give up if nothing is said for this long (7s after the wake phrase, 3s after a reply).
    private var captureTimeout: TimeInterval = waitForCommand

    /// The last few seconds of sound, so a request opened mid-word (or reopened after the recogniser gave up) can be
    /// given the whole utterance from where it started.
    private final class Ring: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [(at: TimeInterval, buffer: AVAudioPCMBuffer)] = []
        private var request: SFSpeechAudioBufferRecognitionRequest?
        func append(_ b: AVAudioPCMBuffer) {
            guard let copy = b.copyBuffer() else { return }
            let now = Date.timeIntervalSinceReferenceDate
            lock.lock(); defer { lock.unlock() }
            items.append((now, copy))
            while let first = items.first, now - first.at > 4 { items.removeFirst() }
            request?.append(b)
        }
        /// Hands over everything heard since `since`, then keeps feeding live sound (in order, under one lock).
        func open(_ r: SFSpeechAudioBufferRecognitionRequest, since: TimeInterval) {
            lock.lock(); defer { lock.unlock() }
            for item in items where item.at >= since { r.append(item.buffer) }
            request = r
        }
        func close() { lock.lock(); request = nil; lock.unlock() }
        func clear() { lock.lock(); items = []; request = nil; lock.unlock() }
    }

    private var engine = AVAudioEngine()
    private let ring = Ring()
    /// Where the current stretch of speech began (a pause of 0.4 s starts a new one).
    private var utteranceStart: TimeInterval = 0
    private var lastLoud: TimeInterval = 0
    /// Sound before this is already in the text and must not be fed again.
    private var consumedUntil: TimeInterval = 0
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var configObserver: NSObjectProtocol?
    private var ticker: Timer?
    private var noiseFloor = 0.01
    private var cooldownUntil = Date.distantPast
    private var requestStarted = Date.distantPast
    private var lastLevelSent = Date.distantPast
    /// This request contains the wake phrase (later ones are pure command).
    private var requestHasWake = false
    private var requestHadText = false
    /// The last text of this request that contained the wake phrase.
    private var requestText = ""
    private var committed = ""
    private var latest = ""
    private var wokeAt = Date.distantPast
    private var lastChange = Date.distantPast

    private var command: String { [committed, latest].filter { !$0.isEmpty }.joined(separator: " ") }

    /// Opens the microphone. Returns whether listening is running (false: no access, no input, or the engine failed).
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        guard VoiceCapture.micStatus == .authorized, VoiceCapture.speechStatus == .authorized, let r = VoiceCapture.recognizer() else { return false }
        recognizer = r
        ListenMic.holdMacMicrophone()
        let echo = echoCancellationToUse
        if echo != startedForEcho {
            // A fresh engine: voice processing changes its format, and the observer below is tied to the engine.
            if let o = configObserver { NotificationCenter.default.removeObserver(o); configObserver = nil }
            engine = AVAudioEngine()
        }
        startedForEcho = echo
        // If the microphone won't start with echo cancellation, listen without it rather than not at all.
        guard openMicrophone(cancellingEcho: echo) || (echo && openMicrophone(cancellingEcho: false)) else { return false }
        isRunning = true
        starts += 1
        noiseFloor = 0.01
        if configObserver == nil {
            // A headset connecting, or echo cancellation settling in, changes the engine's setup: carry on.
            configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setupChanged() }
            }
        }
        return true
    }

    private func setupChanged() {
        guard isRunning else { return }
        if engine.isRunning, engine.inputNode.outputFormat(forBus: 0) == tapFormat { return }
        let settling = reopenLimiter.allow(at: Date.timeIntervalSinceReferenceDate)
        if settling, reopenInPlace() { return }
        // It won't settle or won't reopen: start over. Mid-command, hand over what was said so far first.
        if cancelsEcho, !settling {
            echoUnstable = true
            Log.app.error("Hands-free: the microphone kept changing, listening without echo cancellation")
        }
        if isCapturing { finish() }
        guard isRunning else { return }   // handing over the command may have closed the microphone already
        stop()
        if !start() { onInterrupted() }
    }

    /// Restarts the same engine with a fresh tap. Echo cancellation is left exactly as it is: switching it off and on
    /// again is itself a setup change.
    private func reopenInPlace() -> Bool {
        ListenMic.holdMacMicrophone()
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { return false }
        if format != tapFormat {   // the kept sound and the open request are in the old format
            if isCapturing, !latest.isEmpty { committed = command; latest = "" }
            closeRequest()
            ring.clear()
            consumedUntil = Date.timeIntervalSinceReferenceDate
        }
        installTap(format)
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); return false }
        reopens += 1
        Log.app.info("Hands-free: microphone setup changed, carrying on (\(self.reopens))")
        return true
    }

    private func openMicrophone(cancellingEcho: Bool) -> Bool {
        let input = engine.inputNode
        cancelsEcho = cancellingEcho && VoiceCapture.cancelEcho(engine)
        if !cancelsEcho { VoiceCapture.leaveOtherAudioAlone(engine) }
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { return false }
        installTap(format)
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); return false }
        return true
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        endCapture()
        closeRequest()
        ring.clear()
    }

    /// The "Done" button while listening.
    func finishNow() {
        if isCapturing { finish() }
    }

    /// After Kiki finishes a reply: listen for a follow-up without requiring “Hey Kiki”.
    func beginFollowUp(timeout: TimeInterval = HandsFreePolicy.followUpWindow) {
        guard isRunning, !isCapturing else { return }
        closeRequest()
        captureTimeout = timeout
        isCapturing = true
        requestHasWake = false
        committed = ""; latest = ""
        wokeAt = Date(); lastChange = Date()
        // The microphone was open while she spoke: the follow-up starts from now, not from the end of her sentence.
        consumedUntil = Date.timeIntervalSinceReferenceDate
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        onWake()
    }

    private func installTap(_ format: AVAudioFormat) {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        tapFormat = format
        let ring = self.ring
        let processed = cancelsEcho
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] raw, _ in
            // With echo cancellation the microphone delivers several channels; the first is the cleaned-up voice.
            let buffer = processed ? raw.firstChannel() ?? raw : raw
            ring.append(buffer)
            let level = VoiceCapture.rms(buffer)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(level: level) } }
        }
    }

    private func heard(level: Double) {
        guard isRunning else { return }
        let loud = level > max(0.018, noiseFloor * 2.5)
        let now = Date.timeIntervalSinceReferenceDate
        if loud {
            if now - lastLoud > 0.4 { utteranceStart = now }
            lastLoud = now
        } else if request == nil {
            noiseFloor = noiseFloor * 0.97 + min(level, 0.2) * 0.03
        }
        if request == nil {
            if loud, Date() >= cooldownUntil { openRequest() }
        } else if !isCapturing, now - lastLoud > 1.5 || Date().timeIntervalSince(requestStarted) > HandsFreePolicy.wakeWindow {
            // Whatever was said had no wake phrase and is over (or is long background talk): drop it, so the next
            // "Hey Kiki" starts a request of its own instead of being buried in, or overwritten by, old text.
            // While the sound carries on (music, a long chat) the next request hears the last moment again, so a
            // "Hey Kiki" on the boundary isn't cut in half.
            consumedUntil = now - (now - lastLoud > 1.5 ? 0 : HandsFreePolicy.wakeWindowOverlap)
            closeRequest()
        }
        if isCapturing, Date().timeIntervalSince(lastLevelSent) > 1.0 / 15.0 {
            lastLevelSent = Date()
            onLevel(level)
        }
    }

    private func openRequest() {
        guard let recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.contextualStrings = VoiceCapture.vocabulary + ["volume", "volume 20 percent", "volume 100 percent", "set the volume", "mute"]
        request = req
        requestHasWake = false
        requestHadText = false
        requestStarted = Date()
        ring.open(req, since: max(utteranceStart - 0.35, consumedUntil))
        let mine = req
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let ended = (result?.isFinal ?? false) || error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.request === mine else { return }
                    if let text, !text.isEmpty { self.heard(text: text) }
                    if ended, self.request === mine { self.requestEnded() }
                }
            }
        }
    }

    private static func firstWord(_ s: String) -> String { s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map(String.init) ?? "" }

    private func heard(text: String) {
        lastHeard = text
        requestHadText = true
        defer { if WakeWord.match(text) != nil { requestText = text } }
        if !isCapturing {
            guard let tail = WakeWord.match(text) else { return }
            isCapturing = true
            requestHasWake = true
            committed = ""; latest = tail
            wokeAt = Date(); lastChange = Date()
            ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            onWake()
            if !tail.isEmpty { onPartial(command) }
            return
        }
        let next: String
        if requestHasWake, let tail = WakeWord.match(text) {
            next = tail   // the same breath: what follows the wake phrase
        } else if requestHasWake {
            // After a pause the recogniser starts its text over, without the wake phrase: that is the command.
            // (A correction of the same words keeps its first word; leave what we had.)
            guard Self.firstWord(text) != Self.firstWord(requestText) else { return }
            requestHasWake = false
            if !latest.isEmpty { committed = command; latest = "" }
            next = text
        } else {
            next = WakeWord.match(text) ?? text
            if TranscriptStitcher.startsNewStretch(previous: latest, next: next) { committed = command }
        }
        if next != latest { latest = next; lastChange = Date(); onPartial(command) }
    }

    private func requestEnded() {
        if isCapturing, !latest.isEmpty { committed = command; latest = "" }
        // A request that heard nothing is retried with the same sound; one that produced words has used it.
        if requestHadText { consumedUntil = Date.timeIntervalSinceReferenceDate }
        closeRequest()
        cooldownUntil = Date().addingTimeInterval(0.1)
    }

    private func closeRequest() {
        ring.close()
        request?.endAudio()
        task?.cancel()
        task = nil; request = nil
    }

    /// Ends the command after a short silence (or gives up if only the wake phrase was said).
    private func tick() {
        guard isCapturing else { return }
        let quiet = Date().timeIntervalSince(lastChange)
        let said = command
        if said.isEmpty {
            if Date().timeIntervalSince(wokeAt) > captureTimeout { finish() }
        } else if quiet > (said.last.map { ".?!".contains($0) } ?? false ? 1.0 : 1.5) || Date().timeIntervalSince(wokeAt) > 30 {
            finish()
        }
    }

    private func finish() {
        let said = command.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        endCapture()
        consumedUntil = Date.timeIntervalSinceReferenceDate
        closeRequest()
        cooldownUntil = Date().addingTimeInterval(0.6)
        onCommand(said)
    }

    private func endCapture() {
        ticker?.invalidate(); ticker = nil
        isCapturing = false
        captureTimeout = Self.waitForCommand
        committed = ""; latest = ""
    }
}
