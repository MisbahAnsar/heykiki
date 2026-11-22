import Foundation
import AVFoundation
import Speech
import NudgeCore

/// Optional hands-free mode: listens, on this Mac only, for "Hey Kiki". Off by default.
/// Audio is only handed to the on-device recogniser while someone is actually speaking (a simple
/// loudness gate), nothing is stored, and nothing leaves the Mac. Pauses while Kiki is in use.
@MainActor
final class WakeListener {
    var onWake: ((String) -> Void)?   // command said in the same breath ("" if none)
    private(set) var isRunning = false
    private(set) var lastHeard = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recycle: Timer?
    private var settle: Timer?
    private var loudUntil = Date.distantPast
    private var tail: String?

    func start() {
        guard !isRunning else { return }
        guard VoiceCapture.micStatus == .authorized, VoiceCapture.speechStatus == .authorized else { return }
        guard let r = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              r.supportsOnDeviceRecognition else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.contextualStrings = VoiceCapture.vocabulary
        request = req
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { return }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self, weak req] buffer, _ in
            let loud = VoiceCapture.rms(buffer) > 0.015
            guard let self else { return }
            let now = Date()
            if loud { self.gate.set(now.addingTimeInterval(0.8)) }
            if self.gate.get() > now { req?.append(buffer) }
        }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); return }
        isRunning = true; tail = nil
        task = r.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let failed = error != nil || (result?.isFinal ?? false)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isRunning else { return }
                    if let text { self.heard(text) }
                    if failed && self.tail == nil { self.restart() }
                }
            }
        }
        // The recogniser gives up after about a minute, so renew it quietly.
        recycle = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.tail == nil { self?.restart() } }
        }
    }

    func stop() {
        recycle?.invalidate(); recycle = nil
        settle?.invalidate(); settle = nil
        if isRunning { engine.inputNode.removeTap(onBus: 0); engine.stop() }
        request?.endAudio(); task?.cancel()
        request = nil; task = nil; isRunning = false; tail = nil
    }

    private func restart() { stop(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.start() } }

    private func heard(_ text: String) {
        lastHeard = text
        guard let t = WakeWord.match(text) else { return }
        tail = t
        // Wait for a short pause so a command said in the same breath is captured whole.
        settle?.invalidate()
        settle = Timer.scheduledTimer(withTimeInterval: t.isEmpty ? 0.7 : 1.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let final = self.tail else { return }
                self.stop()
                self.onWake?(final)
            }
        }
    }

    private let gate = Gate()
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock(); private var v = Date.distantPast
        func set(_ d: Date) { lock.lock(); v = d; lock.unlock() }
        func get() -> Date { lock.lock(); defer { lock.unlock() }; return v }
    }
}
