import AVFoundation
import NudgeCore
import NudgeSafeAudio

/// One open microphone.
///
/// Opening one takes about half a second, and a second and a half with echo cancellation. All of it happens on the
/// stream's own queue: the app never freezes for it, and a second stream can be opened while the first still listens.
///
/// Whatever the microphone delivers (a headset at 24 kHz, echo cancellation with nine channels) comes out as 16 kHz mono,
/// so a speech request and the kept sound stay usable when the microphone changes.
final class MicStream: @unchecked Sendable {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    struct Sound: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        /// 0…1 (see `VoiceCapture.rms`).
        let level: Double
        let seconds: TimeInterval
        /// Not a single sample in it: the microphone isn't really delivering yet.
        let isBlank: Bool
    }

    enum Event: Equatable, Sendable {
        case opened
        /// Its setup changed (a headset connected) and it was opened again in place.
        case reopened
        /// It couldn't be opened, or stopped and couldn't be opened again. The stream is closed.
        case failed(String)
    }

    private enum Problem: LocalizedError {
        case noInput, keepsChanging
        var errorDescription: String? { self == .noInput ? "no microphone input" : "its setup kept changing" }
    }

    /// The Mac's own sound is cancelled out of it.
    let cancelsEcho: Bool

    /// On the audio thread.
    private let onSound: @Sendable (MicStream, Sound) -> Void
    private let onEvent: @MainActor (MicStream, Event) -> Void
    private let queue = DispatchQueue(label: "lol.heykiki.app.microphone", qos: .userInitiated)
    private static let attempts = 3

    // Touched only on `queue`.
    private var engine: AVAudioEngine?
    private var input: AVAudioInputNode?
    private var observer: NSObjectProtocol?
    /// What the microphone delivered when the tap was installed.
    private var tapFormat: AVAudioFormat?
    private var limiter = MicReopenLimiter()
    private var closed = false

    init(cancellingEcho: Bool, onSound: @escaping @Sendable (MicStream, Sound) -> Void, onEvent: @escaping @MainActor (MicStream, Event) -> Void) {
        cancelsEcho = cancellingEcho
        self.onSound = onSound
        self.onEvent = onEvent
    }

    /// Opens the microphone. `.opened` or `.failed` follows.
    func open() {
        queue.async { self.attempt(1) }
    }

    /// Closes it for good. `then` runs on the main thread once the microphone is free.
    func close(then: (@MainActor () -> Void)? = nil) {
        queue.async {
            self.closed = true
            self.shutDown()
            if let then { DispatchQueue.main.async { MainActor.assumeIsolated { then() } } }
        }
    }

    // MARK: On the queue

    private func report(_ event: Event) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onEvent(self, event) } }
    }

    private func attempt(_ n: Int) {
        guard !closed else { return }
        do {
            try start()
            report(.opened)
        } catch {
            shutDown()
            Log.app.error("Microphone: attempt \(n) to open it failed: \(error.localizedDescription, privacy: .public)")
            guard n < Self.attempts else { report(.failed(error.localizedDescription)); return }
            // Often it is only busy for a moment: another one is closing, or a headset is connecting.
            queue.asyncAfter(deadline: .now() + 0.3) { self.attempt(n + 1) }
        }
    }

    private func start() throws {
        let engine = AVAudioEngine()
        self.engine = engine
        let input = try SafeAudio.inputNode(of: engine)
        self.input = input
        // Ask macOS to turn other apps down as little as it can while the microphone is open. (With echo cancellation it
        // would otherwise quiet the music it is meant to cancel.)
        let others = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
        if cancelsEcho { try SafeAudio.setVoiceProcessing(true, on: input) }
        input.voiceProcessingOtherAudioDuckingConfiguration = others
        // Before the engine starts: echo cancellation changes the setup as it settles in.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.setupChanged() }
        }
        try listen(to: input)
        try SafeAudio.start(engine)
    }

    private func listen(to input: AVAudioInputNode) throws {
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw Problem.noInput }
        tapFormat = format
        // With echo cancellation the first of several channels is the cleaned-up voice.
        let speech = SpeechSound(channels: cancelsEcho ? 1 : 2)
        try SafeAudio.installTap(on: input, bufferSize: 1024) { [weak self] raw, _ in
            guard let self, let sound = speech.convert(raw) else { return }
            self.onSound(self, sound)
        }
    }

    /// The engine says its setup changed, and has usually stopped.
    private func setupChanged() {
        guard !closed, let engine, let input else { return }
        if engine.isRunning, input.outputFormat(forBus: 0) == tapFormat { return }
        guard limiter.allow(at: Date.timeIntervalSinceReferenceDate) else { fail(Problem.keepsChanging); return }
        ListenMic.holdMacMicrophone()
        do {
            // Echo cancellation is left exactly as it is: switching it off and on again is itself a setup change.
            try listen(to: input)
            try SafeAudio.start(engine)
        } catch {
            // That engine is beyond repair. A new one finds the microphone as it is now.
            shutDown()
            do { try start() } catch { fail(error); return }
        }
        report(.reopened)
    }

    private func fail(_ error: Error) {
        closed = true
        shutDown()
        report(.failed(error.localizedDescription))
    }

    private func shutDown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let engine { SafeAudio.stop(engine, tappedNode: input) }
        engine = nil
        input = nil
    }
}

/// Turns what a microphone delivers into 16 kHz mono. Used by one tap, so from one thread at a time.
final class SpeechSound {
    private let channels: Int
    private var converter: AVAudioConverter?

    /// `channels`: how many of the microphone's channels are mixed together, at most.
    init(channels: Int) { self.channels = channels }

    func convert(_ raw: AVAudioPCMBuffer) -> MicStream.Sound? {
        guard let mono = raw.mono(mixing: channels) else { return nil }
        let seconds = Double(mono.frameLength) / mono.format.sampleRate
        let level = VoiceCapture.rms(mono)
        let blank = mono.isBlank
        guard let buffer = resample(mono) else { return nil }
        return MicStream.Sound(buffer: buffer, level: level, seconds: seconds, isBlank: blank)
    }

    private func resample(_ mono: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let target = MicStream.format
        if mono.format.sampleRate == target.sampleRate { return mono }
        if converter?.inputFormat != mono.format { converter = AVAudioConverter(from: mono.format, to: target) }
        let room = AVAudioFrameCount(Double(mono.frameLength) * target.sampleRate / mono.format.sampleRate) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: room) else { return nil }
        var given = false
        let status = converter.convert(to: out, error: nil) { _, state in
            if given { state.pointee = .noDataNow; return nil }   // more comes with the next buffer
            given = true
            state.pointee = .haveData
            return mono
        }
        return status == .error || out.frameLength == 0 ? nil : out
    }
}

extension AVAudioPCMBuffer {
    /// The first channels mixed into one, as a copy that stays valid after the microphone reuses its buffer.
    func mono(mixing channels: Int) -> AVAudioPCMBuffer? {
        guard frameLength > 0, !format.isInterleaved, let source = floatChannelData,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
              let out = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: frameLength), let target = out.floatChannelData?[0] else { return nil }
        out.frameLength = frameLength
        let frames = Int(frameLength), count = min(max(1, channels), Int(format.channelCount))
        memcpy(target, source[0], frames * MemoryLayout<Float>.size)
        guard count > 1 else { return out }
        for c in 1..<count { for i in 0..<frames { target[i] += source[c][i] } }
        for i in 0..<frames { target[i] /= Float(count) }
        return out
    }

    /// Exact digital silence, which no open microphone delivers.
    var isBlank: Bool {
        guard let samples = floatChannelData?[0] else { return true }
        for i in 0..<Int(frameLength) where samples[i] != 0 { return false }
        return true
    }
}
