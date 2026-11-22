import Foundation
import AVFoundation
import Speech
import NudgeCore

/// Push-to-talk speech capture. On-device recognition only (`requiresOnDeviceRecognition`), live
/// partial results, and a real microphone level for the waveform. The mic runs only between an
/// explicit start (shortcut / mic button) and stop; nothing is recorded to disk.
@MainActor
final class VoiceCapture {
    enum Failure: Error, CustomStringConvertible {
        case micDenied, speechDenied, onDeviceUnsupported, noInput, engine(String)
        var description: String {
            switch self {
            case .micDenied: return "HeyKiki doesn't have microphone access. Allow it in System Settings › Privacy & Security › Microphone, or type your request instead."
            case .speechDenied: return "Speech recognition is off for HeyKiki. Allow it in System Settings › Privacy & Security › Speech Recognition, or type instead."
            case .onDeviceUnsupported: return "On-device speech recognition isn't available for your language. Type your request instead."
            case .noInput: return "No microphone input found."
            case .engine(let m): return "Couldn't start the microphone (\(m))."
            }
        }
    }

    var onLevel: ((Double) -> Void)?
    var onPartial: ((String) -> Void)?
    /// Called once with the final transcript ("" when nothing was heard).
    var onFinal: ((String) -> Void)?
    var onError: ((Failure) -> Void)?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var latest = ""
    /// Earlier sentences. The recogniser restarts its transcript after a long pause, so each finished stretch is kept here.
    private var committed = ""
    /// What has been heard so far, all stretches together.
    private var full: String { [committed, latest].filter { !$0.isEmpty }.joined(separator: " ") }
    private var lastSpeech = Date()
    private var heardSpeech = false
    private var silenceTimer: Timer?
    private var finished = false
    private(set) var isRunning = false
    /// Push-to-talk: while the shortcut is held, silence never ends the session (letting go does).
    var holdToTalk = false

    static var micStatus: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static var speechStatus: SFSpeechRecognizerAuthorizationStatus { SFSpeechRecognizer.authorizationStatus() }

    static func requestPermissions() async -> Failure? {
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else { return .speechDenied }
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        return mic ? nil : .micDenied
    }

    /// Words speech recognition tends to mishear ("MCP" for "Kiki").
    static let vocabulary = ["Kiki", "HeyKiki", "Hey Kiki", "commit message", "deep work", "wind down", "reminder", "tweet", "hashtag", "trendier", "rewrite", "translate"]

    /// The microphone thread hands buffers to whichever recognition request is current.
    /// Sound that arrives before a request exists (the first press, while the recogniser is still loading) is kept and
    /// handed over as soon as there is one, so the first words are never lost.
    private final class RequestBox: @unchecked Sendable {
        private let lock = NSLock(); private var r: SFSpeechAudioBufferRecognitionRequest?
        private var pending: [AVAudioPCMBuffer] = []
        private var buffering = false
        func set(_ x: SFSpeechAudioBufferRecognitionRequest?) {
            lock.lock(); r = x; let flush = x == nil ? [] : pending; if x != nil { pending = [] }; lock.unlock()
            for b in flush { x?.append(b) }
        }
        /// Start keeping sound for a request that isn't there yet.
        func holdUntilReady() { lock.lock(); buffering = true; pending = []; lock.unlock() }
        func append(_ b: AVAudioPCMBuffer) {
            lock.lock()
            if let x = r { lock.unlock(); x.append(b); return }
            if buffering, pending.count < 400, let copy = b.copyBuffer() { pending.append(copy) }
            lock.unlock()
        }
    }
    private let box = RequestBox()
    private var restarts: [Date] = []

    private static var cachedRecognizer: SFSpeechRecognizer?
    static func recognizer() -> SFSpeechRecognizer? {
        if let c = cachedRecognizer { return c }
        let r = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let r, r.supportsOnDeviceRecognition else { return nil }
        cachedRecognizer = r
        return r
    }

    private static var warmed = false
    /// Loads the speech model and wakes the microphone once at launch (only if access is already granted), so the very first
    /// press doesn't spend its first second loading them.
    static func warmUp() {
        guard !warmed, micStatus == .authorized, speechStatus == .authorized, let r = recognizer() else { return }
        warmed = true
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.contextualStrings = vocabulary
        let task = r.recognitionTask(with: req) { _, _ in }
        req.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { task.cancel() }
        let e = AVAudioEngine(); _ = e.inputNode.outputFormat(forBus: 0); e.prepare()
    }

    func start() async {
        guard !isRunning else { return }
        if Self.micStatus != .authorized || Self.speechStatus != .authorized {
            if let f = await Self.requestPermissions() { onError?(f); return }
        }
        latest = ""; committed = ""; finished = false; heardSpeech = false; lastSpeech = Date(); restarts = []

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { onError?(.noInput); return }
        input.removeTap(onBus: 0)
        let box = self.box
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            box.append(buffer)
            let level = VoiceCapture.rms(buffer)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handleLevel(level) } }
        }
        // Microphone first, so nothing said right after the key goes down is missed; the recogniser loads meanwhile.
        box.holdUntilReady()
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            box.set(nil)
            onError?(.engine(error.localizedDescription)); return
        }
        isRunning = true
        guard let r = Self.recognizer() else { teardownAudio(); onError?(.onDeviceUnsupported); return }
        recognizer = r
        beginTask()
        // Done after a short silence once something was said (or 12 s of nothing).
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                if self.holdToTalk { return }
                let quiet = Date().timeIntervalSince(self.lastSpeech)
                // Done sooner after a finished sentence (the recogniser adds . ? !), a little longer after a pause mid-thought.
                let ended = self.latest.last.map { ".?!".contains($0) } ?? false
                if (self.heardSpeech && quiet > (ended ? 0.9 : 1.5)) || (!self.heardSpeech && quiet > 12) { self.stop() }
            }
        }
    }

    /// Starts (or restarts) one recognition request on the running microphone.
    /// The recogniser ends a request on its own after a pause or when it hears nothing for a moment; that must not end
    /// the session or throw away what was already said, so it is simply started again and the earlier text is kept.
    private func beginTask() {
        guard let r = recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.contextualStrings = VoiceCapture.vocabulary
        request = req
        box.set(req)
        let mine = req
        task = r.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let ended = (result?.isFinal ?? false) || error != nil
            let error = error
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.request === mine else { return }   // an old request's late answer
                    if let text, !text.isEmpty {
                        if TranscriptStitcher.startsNewStretch(previous: self.latest, next: text) { self.committed = self.full }
                        if text != self.latest { self.lastSpeech = Date() }
                        self.latest = text; self.heardSpeech = true
                        self.onPartial?(self.full)
                    }
                    guard ended else { return }
                    if !self.isRunning { self.finish(); return }   // we were already stopping: deliver
                    // Nothing heard yet ("no speech detected" comes back almost at once): quietly try again until the 12 s are up.
                    if !self.heardSpeech, (error as NSError?)?.code == 1110 {
                        self.task = nil; self.box.set(nil)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                            MainActor.assumeIsolated { if let self, self.isRunning, self.request === mine { self.beginTask() } }
                        }
                        return
                    }
                    // Still listening: keep what was said and carry on with a fresh request.
                    let now = Date()
                    self.restarts = self.restarts.filter { now.timeIntervalSince($0) < 3 } + [now]
                    if self.restarts.count > 6 { self.stop(); return }   // something is wrong; don't spin
                    if !self.latest.isEmpty { self.committed = self.full; self.latest = "" }
                    self.task = nil
                    self.beginTask()
                }
            }
        }
    }

    /// Stop listening and deliver the final transcript.
    func stop() {
        guard isRunning else { return }
        teardownAudio()
        request?.endAudio()
        // The final result normally arrives within a fraction of a second; deliver what we have if it doesn't.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated { self?.finish() }
        }
    }

    /// Abort without a transcript (Esc / cancel).
    func cancel() {
        finished = true
        teardownAudio()
        task?.cancel()
        task = nil; request = nil
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        teardownAudio()
        task?.finish()
        task = nil; request = nil
        onFinal?(full.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func teardownAudio() {
        box.set(nil)
        silenceTimer?.invalidate(); silenceTimer = nil
        if isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        isRunning = false
        onLevel?(0)
    }

    private var lastLevelSent = Date.distantPast
    private func handleLevel(_ level: Double) {
        guard isRunning else { return }
        if level > 0.18 { lastSpeech = max(lastSpeech, heardSpeech ? Date() : lastSpeech) }
        guard Date().timeIntervalSince(lastLevelSent) > 1.0 / 15.0 else { return }   // ~15 Hz UI updates
        lastLevelSent = Date()
        onLevel?(level)
    }

    nonisolated static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let ch = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 1e-6))          // -120...0
        return Double(max(0, min(1, (db + 55) / 45)))  // -55 dB -> 0, -10 dB -> 1
    }

    /// Transcribes an audio file on-device (used to test the recognition path without speaking).
    static func transcribeFile(_ url: URL) async throws -> String {
        let status: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard status == .authorized else { throw Failure.speechDenied }
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), r.supportsOnDeviceRecognition else { throw Failure.onDeviceUnsupported }
        let req = SFSpeechURLRecognitionRequest(url: url)
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = false
        final class Box: @unchecked Sendable { var task: SFSpeechRecognitionTask?; var done = false }
        let box = Box()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                box.task = r.recognitionTask(with: req) { result, error in
                    guard !box.done else { return }
                    if let error { box.done = true; c.resume(throwing: error); return }
                    if let result, result.isFinal { box.done = true; c.resume(returning: result.bestTranscription.formattedString) }
                }
            }
        } onCancel: { box.task?.cancel() }
    }
}


extension AVAudioPCMBuffer {
    /// A copy that stays valid after the microphone reuses its buffer.
    func copyBuffer() -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength) else { return nil }
        c.frameLength = frameLength
        if let s = floatChannelData, let d = c.floatChannelData {
            for ch in 0..<Int(format.channelCount) { memcpy(d[ch], s[ch], Int(frameLength) * MemoryLayout<Float>.size) }
            return c
        }
        if let s = int16ChannelData, let d = c.int16ChannelData {
            for ch in 0..<Int(format.channelCount) { memcpy(d[ch], s[ch], Int(frameLength) * MemoryLayout<Int16>.size) }
            return c
        }
        return nil
    }
}
