import Foundation
import AVFoundation
import Speech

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
    private var lastSpeech = Date()
    private var heardSpeech = false
    private var silenceTimer: Timer?
    private var finished = false
    private(set) var isRunning = false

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

    func start() async {
        guard !isRunning else { return }
        if let f = await Self.requestPermissions() { onError?(f); return }
        let r = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let r, r.supportsOnDeviceRecognition else { onError?(.onDeviceUnsupported); return }
        recognizer = r
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.contextualStrings = VoiceCapture.vocabulary
        request = req
        latest = ""; finished = false; heardSpeech = false; lastSpeech = Date()

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { onError?(.noInput); return }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak req] buffer, _ in
            req?.append(buffer)
            let level = VoiceCapture.rms(buffer)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handleLevel(level) } }
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            onError?(.engine(error.localizedDescription)); return
        }
        isRunning = true
        task = r.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let text { self.latest = text; self.heardSpeech = true; self.lastSpeech = Date(); self.onPartial?(text) }
                    if isFinal || failed { self.finish() }
                }
            }
        }
        // Auto-stop after ~1.6 s of silence once something was said (or 12 s of nothing).
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                let quiet = Date().timeIntervalSince(self.lastSpeech)
                if (self.heardSpeech && quiet > 1.6) || (!self.heardSpeech && quiet > 12) { self.stop() }
            }
        }
    }

    /// Stop listening and deliver the final transcript.
    func stop() {
        guard isRunning else { return }
        teardownAudio()
        request?.endAudio()
        // Give the recognizer a moment to finalize, then deliver whatever we have.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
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
        onFinal?(latest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func teardownAudio() {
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
