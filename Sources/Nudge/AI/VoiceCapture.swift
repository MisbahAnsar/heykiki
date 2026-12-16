import Foundation
import AVFoundation
import Speech
import NudgeCore

/// Push-to-talk when hands-free isn't listening already (then its open microphone is used, see `WakeListener.beginDirect`):
/// opens a microphone of its own between an explicit start (shortcut / mic button) and the end of the request, with the same
/// listener. On-device recognition only, live partial results, and a real microphone level for the waveform; nothing is
/// recorded to disk.
@MainActor
final class VoiceCapture {
    enum Failure: Error, CustomStringConvertible {
        case micDenied, speechDenied, onDeviceUnsupported, engine(String)
        /// The microphone is open, but nothing can be understood. Says why.
        case trouble(String)
        var description: String {
            switch self {
            case .micDenied: return "HeyKiki doesn't have microphone access. Allow it in System Settings › Privacy & Security › Microphone, or type your request instead."
            case .speechDenied: return "Speech recognition is off for HeyKiki. Allow it in System Settings › Privacy & Security › Speech Recognition, or type instead."
            case .onDeviceUnsupported: return "On-device speech recognition isn't available for your language. Type your request instead."
            case .engine(let m): return "Couldn't start the microphone (\(m))."
            case .trouble(let why): return why
            }
        }
    }

    var onLevel: ((Double) -> Void)?
    var onPartial: ((String) -> Void)?
    /// Called once with the final transcript ("" when nothing was heard).
    var onFinal: ((String) -> Void)?
    var onError: ((Failure) -> Void)?

    private let listener = WakeListener()
    private var asking = false
    private var stopWhenOpen = false
    /// The microphone is open and what is said is being heard.
    private(set) var isRunning = false
    /// Push-to-talk: while the shortcut is held, silence never ends the session (letting go does).
    var holdToTalk = false { didSet { if !holdToTalk { listener.stopHolding() } } }

    init() {
        listener.onPartial = { [weak self] in self?.onPartial?($0) }
        listener.onLevel = { [weak self] in self?.onLevel?($0) }
        listener.onCommand = { [weak self] text in
            self?.close()
            self?.onFinal?(text)
        }
        listener.onOpened = { [weak self] in
            guard let self, self.listener.beginDirect(holding: self.holdToTalk) else { return }
            self.isRunning = true
            if self.stopWhenOpen { self.stop() }
        }
        listener.onInterrupted = { [weak self] why in
            self?.close()
            self?.onError?(.engine(why))
        }
        listener.onTrouble = { [weak self] why in
            self?.close()
            self?.onError?(.trouble(why))
        }
    }

    func start() async {
        guard !asking, !listener.isRunning else { return }
        if Self.micStatus != .authorized || Self.speechStatus != .authorized {
            asking = true
            defer { asking = false }
            if let f = await Self.requestPermissions() { onError?(f); return }
        }
        stopWhenOpen = false
        // The microphone opens in the background; `onOpened` or `onInterrupted` follows.
        if !listener.start() { onError?(.onDeviceUnsupported) }
    }

    /// Stop listening and deliver the final transcript.
    func stop() {
        if isRunning { listener.finishNow() } else if listener.isRunning { stopWhenOpen = true }
    }

    /// Abort without a transcript (Esc / cancel).
    func cancel() { close() }

    private func close() {
        isRunning = false
        listener.stop()
        onLevel?(0)
    }

    // MARK: Access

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

    // MARK: The recogniser

    /// Words speech recognition tends to mishear ("MCP" for "Kiki").
    static let vocabulary = ["Kiki", "HeyKiki", "Hey Kiki", "commit message", "deep work", "wind down", "reminder", "tweet", "hashtag", "trendier", "rewrite", "translate"]

    private static var cachedRecognizer: SFSpeechRecognizer?
    static func recognizer() -> SFSpeechRecognizer? {
        if let c = cachedRecognizer { return c }
        let r = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let r, r.supportsOnDeviceRecognition else { return nil }
        cachedRecognizer = r
        return r
    }

    private static var warmed = false
    /// Loads the on-device speech model once at launch (only if access is already granted), so the first
    /// press doesn't spend its first second loading it. Does not open the microphone.
    static func warmUp() {
        guard !warmed, micStatus == .authorized, speechStatus == .authorized, let r = recognizer() else { return }
        warmed = true
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.contextualStrings = vocabulary
        let task = r.recognitionTask(with: req) { _, _ in }
        req.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { task.cancel() }
        // Do not open the microphone here. Touching the input device at launch makes macOS
        // turn every other app's audio down for as long as HeyKiki is running.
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
