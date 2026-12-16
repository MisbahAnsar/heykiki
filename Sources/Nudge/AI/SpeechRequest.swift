import AVFoundation
import NudgeCore
import Speech

/// One on-device recognition request. Its answers arrive on the main thread.
final class SpeechRequest: @unchecked Sendable {
    struct Reading: Sendable {
        let text: String
        /// The recogniser's other readings, best first.
        let others: [String]
        let isFinal: Bool
    }

    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?

    /// - Parameter punctuation: for dictated requests; the wake phrase does without.
    @MainActor
    init?(punctuation: Bool, onReading: @escaping @MainActor (SpeechRequest, Reading) -> Void, onEnd: @escaping @MainActor (SpeechRequest, SpeechTrouble?) -> Void) {
        guard let recognizer = VoiceCapture.recognizer() else { return nil }
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = punctuation
        request.contextualStrings = VoiceCapture.vocabulary + ["volume", "volume 20 percent", "volume 100 percent", "set the volume", "mute"]
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let reading = result.map { r in
                Reading(text: r.bestTranscription.formattedString,
                        others: r.isFinal ? r.transcriptions.dropFirst().map(\.formattedString) : [], isFinal: r.isFinal)
            }
            let ended = reading?.isFinal == true || error != nil
            let trouble = (error as NSError?).flatMap { SpeechTrouble(errorDomain: $0.domain, code: $0.code) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let reading { onReading(self, reading) }
                    if ended { onEnd(self, trouble) }
                }
            }
        }
    }

    /// From any thread. Sound in one format only.
    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }

    /// No more sound: give the final text.
    func endAudio() { request.endAudio() }

    /// Forget about it.
    @MainActor
    func cancel() {
        request.endAudio()
        task?.cancel()
        task = nil
    }
}
